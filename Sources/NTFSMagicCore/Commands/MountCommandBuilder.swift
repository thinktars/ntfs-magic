import Foundation

public enum MountCommandBuilder {
    public static func isValidDeviceNode(_ deviceNode: String) -> Bool {
        deviceNode.wholeMatch(of: #/\/dev\/disk[0-9]+(?:s[0-9]+)*/#) != nil
    }

    public static func isValidBSDName(_ bsdName: String) -> Bool {
        bsdName.wholeMatch(of: #/disk[0-9]+(?:s[0-9]+)*/#) != nil
    }

    public static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func sanitizedVolumeFolderName(_ volumeName: String, fallbackBSDName: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\0\r\n")
        let filteredScalars = volumeName.unicodeScalars.filter { !forbidden.contains($0) }
        var candidate = String(String.UnicodeScalarView(filteredScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        while candidate.hasPrefix(".") {
            candidate.removeFirst()
        }
        candidate = candidate.trimmingCharacters(in: .whitespacesAndNewlines)

        if !candidate.isEmpty {
            return candidate
        }

        let fallbackScalars = fallbackBSDName.unicodeScalars.filter { !forbidden.contains($0) }
        var fallback = String(String.UnicodeScalarView(fallbackScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while fallback.hasPrefix(".") {
            fallback.removeFirst()
        }
        fallback = fallback.trimmingCharacters(in: .whitespacesAndNewlines)

        return fallback.isEmpty ? "NTFS" : fallback
    }

    public static func ntfs3gOptionsString(
        volumeName: String,
        options: MountOptions,
        uid: UInt32,
        gid: UInt32,
        recoverDirtyVolume: Bool = false
    ) -> String {
        let safeVolumeName = sanitizedVolnameOptionValue(volumeName)
        var parts: [String] = []

        switch options.backend {
        case .macFUSEFSKit:
            // macFUSE FSKit runs as the console user: omit auto_xattr (unsupported under FSKit)
            // and include streams_interface=openxattr so Finder xattr copies succeed.
            parts.append("backend=fskit")
            parts.append("volname=\(safeVolumeName)")
            parts.append("local")
            parts.append("noalerts")
            parts.append("streams_interface=openxattr")
        case .macFUSEVFS:
            parts.append("volname=\(safeVolumeName)")
            parts.append("uid=\(uid)")
            parts.append("gid=\(gid)")
            parts.append("local")
            parts.append("auto_xattr")
        case .fuseT:
            parts.append("volname=\(safeVolumeName)")
            parts.append("uid=\(uid)")
            parts.append("gid=\(gid)")
            parts.append("auto_xattr")
        }

        if options.noAppleDouble {
            parts.append("noappledouble")
        }
        if options.windowsNames {
            parts.append("windows_names")
        }
        if recoverDirtyVolume {
            parts.append("remove_hiberfile")
            parts.append("recover")
        }

        return parts.joined(separator: ",")
    }

    public static func siblingNTFSFixPath(forNTFS3GPath ntfs3gPath: String) -> String {
        URL(fileURLWithPath: ntfs3gPath)
            .deletingLastPathComponent()
            .appendingPathComponent("ntfsfix")
            .path
    }

    public static func resolveTargetMountPoint(
        for volume: NTFSVolume,
        existingEntriesAtVolumes: Set<String> = []
    ) -> String {
        let currentMountPoint = nonEmpty(volume.mountPoint)
        let baseFolderName = sanitizedVolumeFolderName(volume.volumeName, fallbackBSDName: volume.bsdName)
        return resolveMountPoint(
            baseName: baseFolderName,
            currentMountPoint: currentMountPoint,
            existingEntriesAtVolumes: existingEntriesAtVolumes
        )
    }

    /// Builds validated argv for `ntfs-magic-fdmount`, which opens the block device as root
    /// (fd 3), drops completely to `uid:gid`, and execs the patched `ntfs-3g-fskit` on `/dev/fd/3`
    /// inside the logged-in user's FSKit session.
    public static func buildFDMountArguments(
        volume: NTFSVolume,
        ntfs3gPath: String,
        targetMountPoint: String,
        options: MountOptions,
        uid: UInt32,
        gid: UInt32,
        recoverDirtyVolume: Bool = false,
        ntfsfixPath: String? = nil
    ) throws -> [String] {
        guard isValidDeviceNode(volume.deviceNode) else {
            throw MountError.invalidDeviceIdentifier(volume.deviceNode)
        }

        let trimmedBinary = ntfs3gPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBinary.isEmpty else {
            throw MountError.ntfs3gNotInstalled
        }

        let optionsString = ntfs3gOptionsString(
            volumeName: volume.volumeName,
            options: options,
            uid: uid,
            gid: gid,
            recoverDirtyVolume: recoverDirtyVolume
        )

        var args: [String] = [
            String(uid),
            String(gid),
            trimmedBinary,
            volume.deviceNode,
            targetMountPoint,
            optionsString
        ]

        if nonEmpty(volume.mountPoint) != nil || volume.mountState != .unmounted {
            args.append("--was-mounted")
        }
        if recoverDirtyVolume {
            args.append("--recover")
            if let ntfsfixPath = nonEmpty(ntfsfixPath) {
                args.append("--ntfsfix")
                args.append(ntfsfixPath)
            }
        }

        return args
    }

    public static func buildElevatedReadWriteScript(
        volume: NTFSVolume,
        ntfs3gPath: String,
        options: MountOptions,
        uid: UInt32,
        gid: UInt32,
        existingEntriesAtVolumes: Set<String> = [],
        recoverDirtyVolume: Bool = false
    ) throws -> String {
        guard isValidDeviceNode(volume.deviceNode) else {
            throw MountError.invalidDeviceIdentifier(volume.deviceNode)
        }

        let trimmedBinary = ntfs3gPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBinary.isEmpty else {
            throw MountError.ntfs3gNotInstalled
        }

        let currentMountPoint = nonEmpty(volume.mountPoint)
        let targetMountPoint = resolveTargetMountPoint(
            for: volume,
            existingEntriesAtVolumes: existingEntriesAtVolumes
        )

        let quotedDevice = shellQuote(volume.deviceNode)
        let quotedBinary = shellQuote(trimmedBinary)
        let quotedTarget = shellQuote(targetMountPoint)
        let optionsString = ntfs3gOptionsString(
            volumeName: volume.volumeName,
            options: options,
            uid: uid,
            gid: gid,
            recoverDirtyVolume: recoverDirtyVolume
        )
        let quotedOptions = shellQuote(optionsString)

        let wasMounted = currentMountPoint != nil || volume.mountState != .unmounted
        var lines: [String] = ["set -e"]

        if let currentMountPoint {
            let quotedCurrent = shellQuote(currentMountPoint)
            lines.append("/usr/sbin/diskutil unmount \(quotedDevice) || /sbin/umount \(quotedCurrent)")
        } else if volume.mountState != .unmounted {
            lines.append("/usr/sbin/diskutil unmount \(quotedDevice) || /sbin/umount \(quotedDevice)")
        }

        if wasMounted {
            lines.append("/bin/sleep 0.3")
        }

        if recoverDirtyVolume {
            let quotedNTFSFix = shellQuote(siblingNTFSFixPath(forNTFS3GPath: trimmedBinary))
            lines.append("if [ -x \(quotedNTFSFix) ]; then \(quotedNTFSFix) -d \(quotedDevice) >&2 || true; fi")
        }

        lines.append("/bin/mkdir -p \(quotedTarget)")
        lines.append("status=0")
        lines.append("\(quotedBinary) -o \(quotedOptions) \(quotedDevice) \(quotedTarget) || status=$?")
        lines.append("if [ \"$status\" -ne 0 ]; then")
        lines.append("  /bin/rmdir \(quotedTarget) 2>/dev/null || true")
        if wasMounted {
            lines.append("  /usr/sbin/diskutil mount \(quotedDevice) >/dev/null 2>&1 || true")
        }
        lines.append("  exit \"$status\"")
        lines.append("fi")

        return lines.joined(separator: "\n")
    }

    public static func buildElevatedUnmountScript(
        deviceNode: String,
        mountPoint: String?
    ) throws -> String {
        guard isValidDeviceNode(deviceNode) else {
            throw MountError.invalidDeviceIdentifier(deviceNode)
        }

        let quotedDevice = shellQuote(deviceNode)
        if let mountPoint = nonEmpty(mountPoint) {
            let quotedMountPoint = shellQuote(mountPoint)
            return [
                "set -e",
                "/usr/sbin/diskutil unmount \(quotedDevice) || /sbin/umount \(quotedMountPoint)"
            ].joined(separator: "\n")
        }

        return [
            "set -e",
            "/usr/sbin/diskutil unmount \(quotedDevice) || /sbin/umount \(quotedDevice)"
        ].joined(separator: "\n")
    }

    public static func buildElevatedEjectScript(
        parentWholeDisk: String,
        mountPoint: String?
    ) throws -> String {
        guard isValidBSDName(parentWholeDisk) else {
            throw MountError.invalidDeviceIdentifier(parentWholeDisk)
        }

        let quotedDisk = shellQuote(parentWholeDisk)
        var lines: [String] = ["set -e"]
        if let mountPoint = nonEmpty(mountPoint) {
            let quotedMountPoint = shellQuote(mountPoint)
            lines.append("/sbin/umount \(quotedMountPoint) 2>/dev/null || true")
        }
        lines.append("/usr/sbin/diskutil eject \(quotedDisk)")
        return lines.joined(separator: "\n")
    }

    public static func buildAppleScriptAdminInvocation(shellScript: String) -> String {
        let escaped = shellScript
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t")
        return "do shell script \"\(escaped)\" with administrator privileges"
    }

    private static func sanitizedVolnameOptionValue(_ volumeName: String) -> String {
        let forbidden = CharacterSet(charactersIn: ",\0\r\n")
        let filtered = volumeName.unicodeScalars.filter { !forbidden.contains($0) }
        let cleaned = String(String.UnicodeScalarView(filtered))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "NTFS" : cleaned
    }

    private static func resolveMountPoint(
        baseName: String,
        currentMountPoint: String?,
        existingEntriesAtVolumes: Set<String>
    ) -> String {
        let currentFolderName: String? = {
            guard let currentMountPoint, currentMountPoint.hasPrefix("/Volumes/") else { return nil }
            let remainder = String(currentMountPoint.dropFirst("/Volumes/".count))
            return remainder.contains("/") ? nil : remainder
        }()

        if !existingEntriesAtVolumes.contains(baseName) || currentFolderName == baseName {
            return "/Volumes/\(baseName)"
        }

        var suffix = 1
        while existingEntriesAtVolumes.contains("\(baseName) \(suffix)") {
            suffix += 1
        }
        return "/Volumes/\(baseName) \(suffix)"
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
