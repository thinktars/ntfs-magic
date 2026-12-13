import Foundation

public struct DiskPartitionCandidate: Sendable, Equatable, Hashable {
    public let bsdName: String
    public let content: String?
    public let volumeName: String?
    public let mountPoint: String?
    public let sizeBytes: Int64
    public let isOSInternal: Bool

    public init(
        bsdName: String,
        content: String?,
        volumeName: String?,
        mountPoint: String?,
        sizeBytes: Int64,
        isOSInternal: Bool
    ) {
        self.bsdName = bsdName
        self.content = content
        self.volumeName = volumeName
        self.mountPoint = mountPoint
        self.sizeBytes = sizeBytes
        self.isOSInternal = isOSInternal
    }
}

public enum DiskutilPlistParser {
    public static func parseCandidatePartitions(fromListPlist data: Data) throws -> [DiskPartitionCandidate] {
        return []
    }

    public static func parseNTFSVolume(
        fromInfoPlist data: Data,
        activeMounts: [ActiveMountEntry]
    ) throws -> NTFSVolume? {
        return nil
    }
}
