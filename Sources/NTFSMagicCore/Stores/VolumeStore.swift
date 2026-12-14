import Foundation
import Observation

@MainActor
@Observable
public final class VolumeStore {
    public private(set) var volumes: [NTFSVolume] = []
    public private(set) var dependencyStatus: DependencyStatus = DependencyStatus()
    public private(set) var activeOperations: Set<String> = []
    public private(set) var isRefreshing: Bool = false
    public private(set) var lastError: MountError?
    public private(set) var lastErrorVolume: NTFSVolume?
    public private(set) var logs: [LogEntry] = []

    public var options: MountOptions
    public var onProtectedBSDNamesChanged: (@MainActor (Set<String>) -> Void)?

    public var protectedReadWriteBSDNames: Set<String> {
        Set(
            volumes
                .filter { $0.mountState == .readWrite && !activeOperations.contains($0.bsdName) }
                .map(\.bsdName)
        )
    }

    private let discovery: any DiskDiscovering
    private let mountController: any MountControlling
    private let environmentChecker: any EnvironmentChecking
    private let uidProvider: @Sendable () -> UInt32
    private let gidProvider: @Sendable () -> UInt32
    private var activeRefreshCount: Int = 0

    private static let maxLogEntries = 100

    public init(
        discovery: any DiskDiscovering,
        mountController: any MountControlling,
        environmentChecker: any EnvironmentChecking,
        options: MountOptions = MountOptions(),
        uidProvider: @escaping @Sendable () -> UInt32 = { getuid() },
        gidProvider: @escaping @Sendable () -> UInt32 = { getgid() }
    ) {
        self.discovery = discovery
        self.mountController = mountController
        self.environmentChecker = environmentChecker
        self.options = options
        self.uidProvider = uidProvider
        self.gidProvider = gidProvider
    }

    public func isBusy(_ volume: NTFSVolume) -> Bool {
        activeOperations.contains(volume.bsdName)
    }

    public func refresh() async {
        activeRefreshCount += 1
        isRefreshing = true
        defer {
            activeRefreshCount -= 1
            isRefreshing = activeRefreshCount > 0
        }

        await refreshEnvironment()

        do {
            let discovered = try await discovery.discoverVolumes()
            volumes = Self.sortVolumes(discovered)
            notifyProtectedBSDNamesChanged()
        } catch {
            let mountError = Self.asMountError(error)
            if !mountError.isSilentCancellation {
                lastError = mountError
                lastErrorVolume = nil
                appendLog(
                    level: .error,
                    title: "Failed to refresh volumes",
                    detail: mountError.localizedDescription
                )
            }
        }
    }

    public func refreshEnvironment() async {
        dependencyStatus = await environmentChecker.checkDependencies(
            customNTFS3GPath: options.customNTFS3GPath
        )
    }

    public func mountReadWrite(_ volume: NTFSVolume, recoverDirtyVolume: Bool = false) async {
        guard !activeOperations.contains(volume.bsdName) else { return }
        activeOperations.insert(volume.bsdName)
        defer { activeOperations.remove(volume.bsdName) }

        lastError = nil
        lastErrorVolume = nil

        await refreshEnvironment()

        guard let ntfs3gPath = dependencyStatus.ntfs3gPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              !ntfs3gPath.isEmpty else {
            let error = MountError.ntfs3gNotInstalled
            lastError = error
            lastErrorVolume = volume
            appendLog(
                level: .error,
                title: "Mount Read-Write failed (\(volume.volumeName))",
                detail: error.localizedDescription
            )
            return
        }

        let currentOptions = options
        guard dependencyStatus.isBackendAvailable(currentOptions.backend) else {
            let error = MountError.fuseBackendUnavailable(currentOptions.backend)
            lastError = error
            lastErrorVolume = volume
            appendLog(
                level: .error,
                title: "Mount Read-Write failed (\(volume.volumeName))",
                detail: error.localizedDescription
            )
            return
        }

        do {
            let outcome = try await mountController.mountReadWrite(
                volume: volume,
                ntfs3gPath: ntfs3gPath,
                options: currentOptions,
                uid: uidProvider(),
                gid: gidProvider(),
                recoverDirtyVolume: recoverDirtyVolume
            )
            let actionTitle = recoverDirtyVolume ? "Clear Dirty State & Mount RW" : "Mount Read-Write"
            appendLog(
                level: .success,
                title: "Mounted \(volume.volumeName) Read-Write\(recoverDirtyVolume ? " (Recovered)" : "")",
                detail: Self.formatOutcomeDetail(outcome)
            )
            await refresh()
            _ = actionTitle
        } catch {
            let actionTitle = recoverDirtyVolume ? "Clear Dirty State & Mount RW" : "Mount Read-Write"
            await handleOperationError(error, volume: volume, actionTitle: actionTitle)
        }
    }

    public func mountReadOnly(_ volume: NTFSVolume) async {
        guard !activeOperations.contains(volume.bsdName) else { return }
        activeOperations.insert(volume.bsdName)
        notifyProtectedBSDNamesChanged()
        defer {
            activeOperations.remove(volume.bsdName)
            notifyProtectedBSDNamesChanged()
        }

        lastError = nil
        lastErrorVolume = nil

        do {
            let outcome = try await mountController.mountReadOnly(volume: volume)
            appendLog(
                level: .success,
                title: "Mounted \(volume.volumeName) Read-Only",
                detail: Self.formatOutcomeDetail(outcome)
            )
            await refresh()
        } catch {
            await handleOperationError(error, volume: volume, actionTitle: "Mount Read-Only")
        }
    }

    public func eject(_ volume: NTFSVolume) async {
        guard !activeOperations.contains(volume.bsdName) else { return }
        activeOperations.insert(volume.bsdName)
        notifyProtectedBSDNamesChanged()
        defer {
            activeOperations.remove(volume.bsdName)
            notifyProtectedBSDNamesChanged()
        }

        lastError = nil
        lastErrorVolume = nil

        do {
            let outcome = try await mountController.eject(volume: volume)
            appendLog(
                level: .success,
                title: "Ejected \(volume.volumeName)",
                detail: Self.formatOutcomeDetail(outcome)
            )
            await refresh()
        } catch {
            await handleOperationError(error, volume: volume, actionTitle: "Eject")
        }
    }

    public func dismissError() {
        lastError = nil
        lastErrorVolume = nil
    }

    public func clearLogs() {
        logs.removeAll()
    }

    private func handleOperationError(_ error: Error, volume: NTFSVolume, actionTitle: String) async {
        let mountError = Self.asMountError(error)
        if mountError.isSilentCancellation {
            return
        }

        lastError = mountError
        lastErrorVolume = volume
        appendLog(
            level: .error,
            title: "\(actionTitle) failed (\(volume.volumeName))",
            detail: mountError.logDetail
        )
        await refreshVolumesSilently()
    }

    private func refreshVolumesSilently() async {
        activeRefreshCount += 1
        isRefreshing = true
        defer {
            activeRefreshCount -= 1
            isRefreshing = activeRefreshCount > 0
        }

        if let discovered = try? await discovery.discoverVolumes() {
            volumes = Self.sortVolumes(discovered)
            notifyProtectedBSDNamesChanged()
        }
    }

    private func notifyProtectedBSDNamesChanged() {
        onProtectedBSDNamesChanged?(protectedReadWriteBSDNames)
    }

    private func appendLog(level: LogEntry.Level, title: String, detail: String = "") {
        let entry = LogEntry(level: level, title: title, detail: detail)
        logs.insert(entry, at: 0)
        if logs.count > Self.maxLogEntries {
            logs.removeLast(logs.count - Self.maxLogEntries)
        }
    }

    private static func sortVolumes(_ volumes: [NTFSVolume]) -> [NTFSVolume] {
        volumes.sorted { lhs, rhs in
            let nameOrder = lhs.volumeName.localizedCaseInsensitiveCompare(rhs.volumeName)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.bsdName < rhs.bsdName
        }
    }

    private static func asMountError(_ error: Error) -> MountError {
        if let mountError = error as? MountError {
            return mountError
        }
        return .commandFailed(exitCode: 1, detail: error.localizedDescription)
    }

    private static func formatOutcomeDetail(_ outcome: CommandOutcome) -> String {
        let summary = outcome.commandSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        let output = outcome.output.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (summary.isEmpty, output.isEmpty) {
        case (true, true):
            return ""
        case (false, true):
            return summary
        case (true, false):
            return output
        case (false, false):
            return "\(summary)\n\(output)"
        }
    }
}
