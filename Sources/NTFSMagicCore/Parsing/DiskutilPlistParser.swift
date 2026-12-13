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
    private struct DiskListPlist: Decodable {
        let allDisksAndPartitions: [WholeDiskEntry]?

        enum CodingKeys: String, CodingKey {
            case allDisksAndPartitions = "AllDisksAndPartitions"
        }
    }

    private struct WholeDiskEntry: Decodable {
        let deviceIdentifier: String?
        let osInternal: Bool?
        let partitions: [PartitionEntry]?

        enum CodingKeys: String, CodingKey {
            case deviceIdentifier = "DeviceIdentifier"
            case osInternal = "OSInternal"
            case partitions = "Partitions"
        }
    }

    private struct PartitionEntry: Decodable {
        let deviceIdentifier: String?
        let content: String?
        let volumeName: String?
        let mountPoint: String?
        let size: Int64?
        let osInternal: Bool?
        let wholeDisk: Bool?

        enum CodingKeys: String, CodingKey {
            case deviceIdentifier = "DeviceIdentifier"
            case content = "Content"
            case volumeName = "VolumeName"
            case mountPoint = "MountPoint"
            case size = "Size"
            case osInternal = "OSInternal"
            case wholeDisk = "WholeDisk"
        }
    }

    private struct DiskInfoPlist: Decodable {
        let deviceIdentifier: String?
        let deviceNode: String?
        let parentWholeDisk: String?
        let volumeName: String?
        let volumeUUID: String?
        let mountPoint: String?
        let content: String?
        let filesystemType: String?
        let filesystemName: String?
        let filesystemUserVisibleName: String?
        let busProtocol: String?
        let totalSize: Int64?
        let volumeSize: Int64?
        let size: Int64?
        let freeSpace: Int64?
        let volumeFreeSpace: Int64?
        let isInternal: Bool?
        let ejectable: Bool?
        let writableVolume: Bool?
        let writable: Bool?

        enum CodingKeys: String, CodingKey {
            case deviceIdentifier = "DeviceIdentifier"
            case deviceNode = "DeviceNode"
            case parentWholeDisk = "ParentWholeDisk"
            case volumeName = "VolumeName"
            case volumeUUID = "VolumeUUID"
            case mountPoint = "MountPoint"
            case content = "Content"
            case filesystemType = "FilesystemType"
            case filesystemName = "FilesystemName"
            case filesystemUserVisibleName = "FilesystemUserVisibleName"
            case busProtocol = "BusProtocol"
            case totalSize = "TotalSize"
            case volumeSize = "VolumeSize"
            case size = "Size"
            case freeSpace = "FreeSpace"
            case volumeFreeSpace = "VolumeFreeSpace"
            case isInternal = "Internal"
            case ejectable = "Ejectable"
            case writableVolume = "WritableVolume"
            case writable = "Writable"
        }
    }

    public static func parseCandidatePartitions(fromListPlist data: Data) throws -> [DiskPartitionCandidate] {
        let decoder = PropertyListDecoder()
        let list = try decoder.decode(DiskListPlist.self, from: data)
        guard let disks = list.allDisksAndPartitions else {
            return []
        }

        var candidates: [DiskPartitionCandidate] = []
        for disk in disks {
            let diskIsInternal = disk.osInternal ?? false
            guard let partitions = disk.partitions else { continue }

            for partition in partitions {
                if partition.wholeDisk == true { continue }
                guard let bsdName = nonEmpty(partition.deviceIdentifier) else { continue }

                let content = nonEmpty(partition.content)
                if shouldSkipPartitionContent(content) { continue }

                candidates.append(
                    DiskPartitionCandidate(
                        bsdName: bsdName,
                        content: content,
                        volumeName: nonEmpty(partition.volumeName),
                        mountPoint: nonEmpty(partition.mountPoint),
                        sizeBytes: partition.size ?? 0,
                        isOSInternal: partition.osInternal ?? diskIsInternal
                    )
                )
            }
        }

        return candidates
    }

    public static func parseNTFSVolume(
        fromInfoPlist data: Data,
        activeMounts: [ActiveMountEntry]
    ) throws -> NTFSVolume? {
        let decoder = PropertyListDecoder()
        let info = try decoder.decode(DiskInfoPlist.self, from: data)

        guard let bsdName = nonEmpty(info.deviceIdentifier) else {
            return nil
        }

        let deviceNode = nonEmpty(info.deviceNode) ?? "/dev/\(bsdName)"
        let parentWholeDisk = nonEmpty(info.parentWholeDisk) ?? deriveParentWholeDisk(from: bsdName)
        let rawVolumeName = nonEmpty(info.volumeName)
        let diskutilMountPoint = nonEmpty(info.mountPoint)

        let matchedMount = MountTableParser.matchMount(
            forDeviceNode: deviceNode,
            diskutilMountPoint: diskutilMountPoint,
            volumeName: rawVolumeName,
            in: activeMounts
        )

        let hasExplicitNTFSFilesystem = [
            info.filesystemType,
            info.filesystemName,
            info.filesystemUserVisibleName
        ]
        .compactMap { nonEmpty($0)?.lowercased() }
        .contains { $0.contains("ntfs") }

        let isWindowsPartitionContent: Bool = {
            guard let content = nonEmpty(info.content)?.lowercased() else {
                return false
            }
            return content == "microsoft basic data" || content == "windows_ntfs"
        }()

        let hasActiveNTFSOrFUSEMount: Bool = {
            guard let matchedMount else { return false }
            return MountTableParser.isNTFSOrFUSEFilesystem(matchedMount.filesystemType)
        }()

        guard hasExplicitNTFSFilesystem || (isWindowsPartitionContent && hasActiveNTFSOrFUSEMount) else {
            return nil
        }

        let mountState: MountState
        let effectiveMountPoint: String?
        let activeFilesystemType: String?

        if let matchedMount {
            mountState = MountTableParser.mountState(for: matchedMount)
            effectiveMountPoint = nonEmpty(matchedMount.mountPoint) ?? diskutilMountPoint
            activeFilesystemType = nonEmpty(matchedMount.filesystemType)
        } else if let diskutilMountPoint {
            let isWritable = info.writableVolume ?? info.writable ?? false
            mountState = isWritable ? .readWrite : .readOnly
            effectiveMountPoint = diskutilMountPoint
            activeFilesystemType = nonEmpty(info.filesystemType)
        } else {
            mountState = .unmounted
            effectiveMountPoint = nil
            activeFilesystemType = nil
        }

        let resolvedVolumeName: String = {
            if let rawVolumeName {
                return rawVolumeName
            }
            if let effectiveMountPoint, effectiveMountPoint.hasPrefix("/Volumes/") {
                let candidate = URL(fileURLWithPath: effectiveMountPoint).lastPathComponent
                if !candidate.isEmpty && candidate != "Volumes" {
                    return candidate
                }
            }
            return bsdName
        }()

        let totalBytes = info.totalSize ?? info.volumeSize ?? info.size ?? 0
        let freeBytes: Int64? = mountState == .unmounted
            ? nil
            : (info.freeSpace ?? info.volumeFreeSpace)
        let isInternal = info.isInternal ?? false
        let isEjectable = info.ejectable ?? !isInternal

        return NTFSVolume(
            bsdName: bsdName,
            deviceNode: deviceNode,
            parentWholeDisk: parentWholeDisk,
            volumeName: resolvedVolumeName,
            volumeUUID: nonEmpty(info.volumeUUID),
            mountPoint: effectiveMountPoint,
            mountState: mountState,
            activeFilesystemType: activeFilesystemType,
            busProtocol: nonEmpty(info.busProtocol),
            totalBytes: totalBytes,
            freeBytes: freeBytes,
            isInternal: isInternal,
            isEjectable: isEjectable
        )
    }

    private static func shouldSkipPartitionContent(_ content: String?) -> Bool {
        guard let content else { return false }
        let lower = content.lowercased()
        if lower == "efi" { return true }
        if lower == "microsoft reserved" { return true }
        if lower.contains("apfs") { return true }
        if lower.contains("hfs") { return true }
        if lower.contains("partition_scheme") || lower.contains("partition_map") { return true }
        if lower == "apple_boot"
            || lower == "apple_recovery"
            || lower == "apple_corestorage"
            || lower == "apple_kernelcoredump" {
            return true
        }
        return false
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func deriveParentWholeDisk(from bsdName: String) -> String {
        if let match = bsdName.firstMatch(of: #/^(disk[0-9]+)/#) {
            return String(match.output.1)
        }
        return bsdName
    }
}
