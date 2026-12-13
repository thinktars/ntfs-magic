import Foundation

public enum NTFS3GErrorClassifier {
    public static func classify(
        exitCode: Int32,
        stderr: String,
        volumeName: String
    ) -> MountError {
        let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        if exitCode == -128
            || lower.contains("user canceled")
            || lower.contains("user cancelled")
            || lower.contains("-128") {
            return .userCancelled
        }

        if lower.contains("incorrect password")
            || lower.contains("sorry, try again")
            || lower.contains("a password is required") {
            return .authenticationFailed
        }

        // macOS TCC returns EPERM ("Operation not permitted") when opening /dev/disk*
        // without Full Disk Access, and ntfs-3g ALSO prints its generic "unsafe state /
        // hibernation or fast restarting" message for EPERM. Check EPERM first!
        if lower.contains("operation not permitted") {
            return .fullDiskAccessRequired(detail: trimmed)
        }

        if lower.contains("hibernated")
            || lower.contains("metadata kept in windows cache")
            || lower.contains("unclean file system")
            || lower.contains("fast restart")
            || lower.contains("fast startup") {
            return .windowsHibernatedOrDirty(volumeName: volumeName, detail: trimmed)
        }

        if lower.contains("fskit")
            || lower.contains("file system extension")
            || lower.contains("not enabled")
            || lower.contains("not registered")
            || lower.contains("macfuse-local") {
            return .fskitExtensionDisabled(detail: trimmed)
        }

        if lower.contains("resource busy")
            || lower.contains("failed to unmount")
            || lower.contains("exclusively opened")
            || lower.contains("couldn't unmount")
            || lower.contains("could not unmount") {
            return .volumeBusy(volumeName: volumeName, detail: trimmed)
        }

        return .commandFailed(exitCode: exitCode, detail: trimmed)
    }
}
