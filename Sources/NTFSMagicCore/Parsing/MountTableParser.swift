import Foundation

public struct ActiveMountEntry: Sendable, Equatable, Hashable {
    public let deviceFrom: String
    public let mountPoint: String
    public let filesystemType: String
    public let isReadOnly: Bool

    public init(
        deviceFrom: String,
        mountPoint: String,
        filesystemType: String,
        isReadOnly: Bool
    ) {
        self.deviceFrom = deviceFrom
        self.mountPoint = mountPoint
        self.filesystemType = filesystemType
        self.isReadOnly = isReadOnly
    }
}

public enum MountTableParser {
    public static func matchMount(
        forDeviceNode deviceNode: String,
        diskutilMountPoint: String?,
        volumeName: String?,
        in entries: [ActiveMountEntry]
    ) -> ActiveMountEntry? {
        return nil
    }

    public static func mountState(for entry: ActiveMountEntry?) -> MountState {
        return .unmounted
    }
}
