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

    private let discovery: any DiskDiscovering
    private let mountController: any MountControlling
    private let environmentChecker: any EnvironmentChecking
    private let uidProvider: @Sendable () -> UInt32
    private let gidProvider: @Sendable () -> UInt32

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
        // Implemented in Lane 1
    }

    public func refreshEnvironment() async {
        // Implemented in Lane 1
    }

    public func mountReadWrite(_ volume: NTFSVolume) async {
        // Implemented in Lane 1
    }

    public func mountReadOnly(_ volume: NTFSVolume) async {
        // Implemented in Lane 1
    }

    public func eject(_ volume: NTFSVolume) async {
        // Implemented in Lane 1
    }

    public func dismissError() {
        lastError = nil
        lastErrorVolume = nil
    }

    public func clearLogs() {
        logs.removeAll()
    }
}
