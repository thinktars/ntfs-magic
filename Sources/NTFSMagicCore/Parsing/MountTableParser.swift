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
        // Under macFUSE FSKit, macOS may auto-mount the raw physical device read-only
        // alongside the active writable FUSE virtual volume. Prefer an active writable
        // FUSE mount matching the volume's /Volumes/<name> path over a duplicate RO ntfs mount.
        if let volumeName = volumeName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !volumeName.isEmpty {
            let expectedPath = normalizedPath("/Volumes/\(volumeName)")
            if let writableFUSE = entries.first(where: {
                !$0.isReadOnly
                    && normalizedPath($0.mountPoint) == expectedPath
                    && isFUSEFilesystem($0.filesystemType)
            }) {
                return writableFUSE
            }
        }

        if !deviceNode.isEmpty,
           let directMatch = entries.first(where: { $0.deviceFrom == deviceNode }) {
            return directMatch
        }

        if let diskutilMountPoint = nonEmptyNormalizedPath(diskutilMountPoint),
           let mountPointMatch = entries.first(where: {
               normalizedPath($0.mountPoint) == diskutilMountPoint
           }) {
            return mountPointMatch
        }

        if let volumeName = volumeName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !volumeName.isEmpty {
            let expectedPath = normalizedPath("/Volumes/\(volumeName)")
            if let fallbackMatch = entries.first(where: {
                normalizedPath($0.mountPoint) == expectedPath
                    && isNTFSOrFUSEFilesystem($0.filesystemType)
            }) {
                return fallbackMatch
            }
        }

        return nil
    }

    public static func mountState(for entry: ActiveMountEntry?) -> MountState {
        guard let entry else { return .unmounted }
        return entry.isReadOnly ? .readOnly : .readWrite
    }

    internal static func isFUSEFilesystem(_ fsType: String) -> Bool {
        let lower = fsType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        return lower.contains("fuse")
            || lower.contains("fskit")
            || lower == "nfs"
            || lower.hasPrefix("nfs")
    }

    internal static func isNTFSOrFUSEFilesystem(_ fsType: String) -> Bool {
        let lower = fsType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        return lower.contains("ntfs")
            || lower.contains("fuse")
            || lower.contains("fskit")
            || lower == "nfs"
            || lower.hasPrefix("nfs")
    }

    private static func nonEmptyNormalizedPath(_ path: String?) -> String? {
        guard let path else { return nil }
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return normalizedPath(trimmed)
    }

    private static func normalizedPath(_ path: String) -> String {
        guard path.count > 1 else { return path }
        var result = path
        while result.count > 1 && result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }
}
