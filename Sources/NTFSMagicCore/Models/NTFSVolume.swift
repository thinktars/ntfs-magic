import Foundation

public struct NTFSVolume: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { bsdName }

    public let bsdName: String
    public let deviceNode: String
    public let parentWholeDisk: String
    public let volumeName: String
    public let volumeUUID: String?
    public let mountPoint: String?
    public let mountState: MountState
    public let activeFilesystemType: String?
    public let busProtocol: String?
    public let totalBytes: Int64
    public let freeBytes: Int64?
    public let isInternal: Bool
    public let isEjectable: Bool

    public init(
        bsdName: String,
        deviceNode: String,
        parentWholeDisk: String,
        volumeName: String,
        volumeUUID: String? = nil,
        mountPoint: String? = nil,
        mountState: MountState,
        activeFilesystemType: String? = nil,
        busProtocol: String? = nil,
        totalBytes: Int64,
        freeBytes: Int64? = nil,
        isInternal: Bool = false,
        isEjectable: Bool = true
    ) {
        self.bsdName = bsdName
        self.deviceNode = deviceNode
        self.parentWholeDisk = parentWholeDisk
        self.volumeName = volumeName
        self.volumeUUID = volumeUUID
        self.mountPoint = mountPoint
        self.mountState = mountState
        self.activeFilesystemType = activeFilesystemType
        self.busProtocol = busProtocol
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
        self.isInternal = isInternal
        self.isEjectable = isEjectable
    }

    public var usedBytes: Int64? {
        guard let freeBytes else { return nil }
        return max(0, totalBytes - freeBytes)
    }

    public var usedFraction: Double? {
        guard totalBytes > 0, let usedBytes else { return nil }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }
}
