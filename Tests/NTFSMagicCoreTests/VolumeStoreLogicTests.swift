import Foundation
import Testing
@testable import NTFSMagicCore

private actor MockDiskDiscovery: DiskDiscovering {
    var volumes: [NTFSVolume]
    var error: (any Error)?
    private(set) var callCount: Int = 0

    init(volumes: [NTFSVolume] = [], error: (any Error)? = nil) {
        self.volumes = volumes
        self.error = error
    }

    func setVolumes(_ volumes: [NTFSVolume]) {
        self.volumes = volumes
    }

    func discoverVolumes() async throws -> [NTFSVolume] {
        callCount += 1
        if let error {
            throw error
        }
        return volumes
    }
}

private actor MockEnvironmentChecker: EnvironmentChecking {
    var status: DependencyStatus
    private(set) var lastCustomPath: String?
    private(set) var callCount: Int = 0

    init(status: DependencyStatus) {
        self.status = status
    }

    func setStatus(_ status: DependencyStatus) {
        self.status = status
    }

    func checkDependencies(customNTFS3GPath: String) async -> DependencyStatus {
        callCount += 1
        lastCustomPath = customNTFS3GPath
        return status
    }
}

private actor MockMountController: MountControlling {
    struct ReadWriteCall: Sendable, Equatable {
        let bsdName: String
        let ntfs3gPath: String
        let options: MountOptions
        let uid: UInt32
        let gid: UInt32
        let recoverDirtyVolume: Bool
    }

    var readWriteResult: Result<CommandOutcome, any Error> = .success(
        CommandOutcome(commandSummary: "ntfs-3g mount", output: "ok")
    )
    var readOnlyResult: Result<CommandOutcome, any Error> = .success(
        CommandOutcome(commandSummary: "diskutil mount", output: "mounted")
    )
    var ejectResult: Result<CommandOutcome, any Error> = .success(
        CommandOutcome(commandSummary: "diskutil eject", output: "ejected")
    )

    private(set) var readWriteCalls: [ReadWriteCall] = []
    private(set) var readOnlyCalls: [String] = []
    private(set) var ejectCalls: [String] = []

    private var readWriteGate: CheckedContinuation<Void, Never>?
    private var readWriteStarted: CheckedContinuation<Void, Never>?
    private var holdReadWrite: Bool = false

    func enableReadWriteHold() {
        holdReadWrite = true
    }

    func waitForReadWriteStart() async {
        if !readWriteCalls.isEmpty { return }
        await withCheckedContinuation { continuation in
            readWriteStarted = continuation
        }
    }

    func releaseReadWriteHold() {
        holdReadWrite = false
        readWriteGate?.resume()
        readWriteGate = nil
    }

    func setReadWriteResult(_ result: Result<CommandOutcome, any Error>) {
        readWriteResult = result
    }

    func setReadOnlyResult(_ result: Result<CommandOutcome, any Error>) {
        readOnlyResult = result
    }

    func setEjectResult(_ result: Result<CommandOutcome, any Error>) {
        ejectResult = result
    }

    func mountReadWrite(
        volume: NTFSVolume,
        ntfs3gPath: String,
        options: MountOptions,
        uid: UInt32,
        gid: UInt32,
        recoverDirtyVolume: Bool
    ) async throws -> CommandOutcome {
        readWriteCalls.append(
            ReadWriteCall(
                bsdName: volume.bsdName,
                ntfs3gPath: ntfs3gPath,
                options: options,
                uid: uid,
                gid: gid,
                recoverDirtyVolume: recoverDirtyVolume
            )
        )
        readWriteStarted?.resume()
        readWriteStarted = nil

        if holdReadWrite {
            await withCheckedContinuation { continuation in
                readWriteGate = continuation
            }
        }

        return try readWriteResult.get()
    }

    func mountReadOnly(volume: NTFSVolume) async throws -> CommandOutcome {
        readOnlyCalls.append(volume.bsdName)
        return try readOnlyResult.get()
    }

    func eject(volume: NTFSVolume) async throws -> CommandOutcome {
        ejectCalls.append(volume.bsdName)
        return try ejectResult.get()
    }
}

@Suite("VolumeStoreLogic")
@MainActor
struct VolumeStoreLogicTests {
    private static func makeVolume(
        bsdName: String = "disk13s2",
        name: String = "Seagate Backup Plus Drive",
        state: MountState = .readOnly
    ) -> NTFSVolume {
        NTFSVolume(
            bsdName: bsdName,
            deviceNode: "/dev/\(bsdName)",
            parentWholeDisk: "disk13",
            volumeName: name,
            mountPoint: state == .unmounted ? nil : "/Volumes/\(name)",
            mountState: state,
            totalBytes: 4_000_650_883_072,
            freeBytes: 2_919_852_158_976
        )
    }

    private static let readyStatus = DependencyStatus(
        ntfs3gPath: "/opt/homebrew/bin/ntfs-3g",
        macFUSEInstalled: true,
        macFUSEVersion: "5.0.0",
        macFUSEFSKitBundlePresent: true,
        fuseTInstalled: true
    )

    @Test("Refreshes and sorts volumes by volumeName case-insensitively then bsdName")
    func sortsVolumesByNameThenBSDName() async {
        let v1 = Self.makeVolume(bsdName: "disk14s2", name: "zebra")
        let v2 = Self.makeVolume(bsdName: "disk13s2", name: "Archive")
        let v3 = Self.makeVolume(bsdName: "disk13s1", name: "archive")
        let v4 = Self.makeVolume(bsdName: "disk15s1", name: "Backup")

        let discovery = MockDiskDiscovery(volumes: [v1, v2, v3, v4])
        let controller = MockMountController()
        let checker = MockEnvironmentChecker(status: Self.readyStatus)

        let store = VolumeStore(
            discovery: discovery,
            mountController: controller,
            environmentChecker: checker
        )

        await store.refresh()

        #expect(store.isRefreshing == false)
        #expect(store.volumes.map(\.bsdName) == ["disk13s1", "disk13s2", "disk15s1", "disk14s2"])
    }

    @Test("Refreshes environment using configured customNTFS3GPath")
    func refreshesEnvironmentWithCustomPath() async {
        let discovery = MockDiskDiscovery()
        let controller = MockMountController()
        let checker = MockEnvironmentChecker(status: Self.readyStatus)

        let store = VolumeStore(
            discovery: discovery,
            mountController: controller,
            environmentChecker: checker,
            options: MountOptions(customNTFS3GPath: "/custom/bin/ntfs-3g")
        )

        await store.refreshEnvironment()

        #expect(store.dependencyStatus == Self.readyStatus)
        #expect(await checker.lastCustomPath == "/custom/bin/ntfs-3g")
    }

    @Test("Checks ntfs-3g presence and backend availability before calling mountController")
    func checksDependenciesBeforeMountingReadWrite() async {
        let volume = Self.makeVolume()
        let discovery = MockDiskDiscovery(volumes: [volume])
        let controller = MockMountController()
        let missingNTFS3G = MockEnvironmentChecker(
            status: DependencyStatus(
                ntfs3gPath: nil,
                macFUSEInstalled: true,
                macFUSEFSKitBundlePresent: true
            )
        )

        let storeMissingBin = VolumeStore(
            discovery: discovery,
            mountController: controller,
            environmentChecker: missingNTFS3G
        )

        await storeMissingBin.mountReadWrite(volume)
        #expect(storeMissingBin.lastError == .ntfs3gNotInstalled)
        #expect(storeMissingBin.lastErrorVolume == volume)
        #expect(await controller.readWriteCalls.isEmpty)

        let missingBackend = MockEnvironmentChecker(
            status: DependencyStatus(
                ntfs3gPath: "/opt/homebrew/bin/ntfs-3g",
                macFUSEInstalled: true,
                macFUSEFSKitBundlePresent: false,
                fuseTInstalled: false
            )
        )
        let storeMissingBackend = VolumeStore(
            discovery: discovery,
            mountController: controller,
            environmentChecker: missingBackend,
            options: MountOptions(backend: .macFUSEFSKit)
        )

        await storeMissingBackend.mountReadWrite(volume)
        #expect(storeMissingBackend.lastError == .fuseBackendUnavailable(.macFUSEFSKit))
        #expect(storeMissingBackend.lastErrorVolume == volume)
        #expect(await controller.readWriteCalls.isEmpty)
    }

    @Test("Mounts read-write, passes uid/gid, logs outcome, and refreshes volumes")
    func mountsReadWriteSuccessfully() async {
        let roVolume = Self.makeVolume(state: .readOnly)
        let rwVolume = Self.makeVolume(state: .readWrite)
        let discovery = MockDiskDiscovery(volumes: [rwVolume])
        let controller = MockMountController()
        let checker = MockEnvironmentChecker(status: Self.readyStatus)

        let store = VolumeStore(
            discovery: discovery,
            mountController: controller,
            environmentChecker: checker,
            options: MountOptions(backend: .macFUSEFSKit, windowsNames: true, noAppleDouble: false),
            uidProvider: { 501 },
            gidProvider: { 20 }
        )

        await store.mountReadWrite(roVolume)

        let calls = await controller.readWriteCalls
        #expect(calls.count == 1)
        #expect(calls[0].bsdName == "disk13s2")
        #expect(calls[0].ntfs3gPath == "/opt/homebrew/bin/ntfs-3g")
        #expect(calls[0].uid == 501)
        #expect(calls[0].gid == 20)
        #expect(calls[0].options.noAppleDouble == false)
        #expect(calls[0].recoverDirtyVolume == false)

        await store.mountReadWrite(roVolume, recoverDirtyVolume: true)
        let recoveryCalls = await controller.readWriteCalls
        #expect(recoveryCalls.count == 2)
        #expect(recoveryCalls[1].recoverDirtyVolume == true)

        #expect(store.lastError == nil)
        #expect(store.isBusy(roVolume) == false)
        #expect(store.volumes.first?.mountState == .readWrite)
        #expect(store.logs.count == 2)
        #expect(store.logs.first?.level == .success)
    }

    @Test("Locks activeOperations per bsdName and ignores duplicate concurrent operations")
    func locksActiveOperationsPerBSDName() async {
        let volume = Self.makeVolume(bsdName: "disk13s2")
        let discovery = MockDiskDiscovery(volumes: [volume])
        let controller = MockMountController()
        await controller.enableReadWriteHold()
        let checker = MockEnvironmentChecker(status: Self.readyStatus)

        let store = VolumeStore(
            discovery: discovery,
            mountController: controller,
            environmentChecker: checker
        )

        let firstTask = Task { @MainActor in
            await store.mountReadWrite(volume)
        }

        await controller.waitForReadWriteStart()
        #expect(store.isBusy(volume) == true)
        #expect(store.activeOperations.contains("disk13s2"))

        // Concurrent duplicate call for same bsdName should be ignored
        await store.mountReadWrite(volume)
        await store.mountReadOnly(volume)
        await store.eject(volume)

        #expect(await controller.readWriteCalls.count == 1)
        #expect(await controller.readOnlyCalls.isEmpty)
        #expect(await controller.ejectCalls.isEmpty)

        await controller.releaseReadWriteHold()
        await firstTask.value

        #expect(store.isBusy(volume) == false)
        #expect(store.activeOperations.isEmpty)
    }

    @Test("Ignores .userCancelled silently without setting lastError")
    func ignoresUserCancelledSilently() async {
        let volume = Self.makeVolume()
        let discovery = MockDiskDiscovery(volumes: [volume])
        let controller = MockMountController()
        await controller.setReadWriteResult(.failure(MountError.userCancelled))
        let checker = MockEnvironmentChecker(status: Self.readyStatus)

        let store = VolumeStore(
            discovery: discovery,
            mountController: controller,
            environmentChecker: checker
        )

        await store.mountReadWrite(volume)

        #expect(store.lastError == nil)
        #expect(store.lastErrorVolume == nil)
        #expect(store.isBusy(volume) == false)
    }

    @Test("Surfaces mountReadOnly and eject outcomes and errors cleanly")
    func handlesMountReadOnlyAndEject() async {
        let volume = Self.makeVolume(state: .readWrite)
        let discovery = MockDiskDiscovery(volumes: [])
        let controller = MockMountController()
        let checker = MockEnvironmentChecker(status: Self.readyStatus)

        let store = VolumeStore(
            discovery: discovery,
            mountController: controller,
            environmentChecker: checker
        )

        await store.mountReadOnly(volume)
        #expect(await controller.readOnlyCalls == ["disk13s2"])
        #expect(store.lastError == nil)

        await controller.setEjectResult(.failure(MountError.volumeBusy(volumeName: volume.volumeName)))
        await store.eject(volume)
        #expect(await controller.ejectCalls == ["disk13s2"])
        #expect(store.lastError == .volumeBusy(volumeName: volume.volumeName))
        #expect(store.lastErrorVolume == volume)

        store.dismissError()
        #expect(store.lastError == nil)
        #expect(store.lastErrorVolume == nil)
    }

    @Test("Caps logs at 100 entries with newest first")
    func capsLogsAt100EntriesNewestFirst() async {
        let discovery = MockDiskDiscovery()
        let controller = MockMountController()
        let checker = MockEnvironmentChecker(status: Self.readyStatus)

        let store = VolumeStore(
            discovery: discovery,
            mountController: controller,
            environmentChecker: checker
        )

        for index in 1...110 {
            let volume = Self.makeVolume(bsdName: "disk13s2", name: "Drive-\(index)")
            await store.mountReadOnly(volume)
        }

        #expect(store.logs.count == 100)
        #expect(store.logs.first?.title.contains("Drive-110") == true)
        #expect(store.logs.last?.title.contains("Drive-11") == true)

        store.clearLogs()
        #expect(store.logs.isEmpty)
    }
}
