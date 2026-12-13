import Foundation

public enum MountError: Error, Sendable, Equatable, Hashable, LocalizedError {
    case userCancelled
    case authenticationFailed
    case fullDiskAccessRequired(detail: String = "")
    case ntfs3gNotInstalled
    case fuseBackendUnavailable(FUSEBackend)
    case fskitExtensionDisabled(detail: String)
    case windowsHibernatedOrDirty(volumeName: String, detail: String = "")
    case volumeBusy(volumeName: String, detail: String = "")
    case invalidDeviceIdentifier(String)
    case commandFailed(exitCode: Int32, detail: String)

    public var isSilentCancellation: Bool {
        if case .userCancelled = self { return true }
        return false
    }

    public var title: String {
        switch self {
        case .userCancelled:
            return "Cancelled"
        case .authenticationFailed:
            return "Incorrect Administrator Password"
        case .fullDiskAccessRequired:
            return "Full Disk Access Required"
        case .ntfs3gNotInstalled:
            return "ntfs-3g Not Installed"
        case .fuseBackendUnavailable(let backend):
            return "\(backend.shortName) Unavailable"
        case .fskitExtensionDisabled:
            return "File System Extension Disabled"
        case .windowsHibernatedOrDirty(let name, _):
            return "\(name) Needs Dirty State Cleared"
        case .volumeBusy(let name, _):
            return "\(name) Is Currently In Use"
        case .invalidDeviceIdentifier:
            return "Invalid Disk Identifier"
        case .commandFailed:
            return "Mount Operation Failed"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .userCancelled:
            return "Administrator authorization was cancelled."
        case .authenticationFailed:
            return "The administrator password was not accepted. Please try again."
        case .fullDiskAccessRequired:
            return "macOS blocked access to the raw disk device (Operation not permitted). Grant Full Disk Access to NTFS Magic in System Settings → Privacy & Security → Full Disk Access, then quit and reopen NTFS Magic."
        case .ntfs3gNotInstalled:
            return "Install ntfs-3g via Homebrew to enable NTFS write access: \(DependencyStatus.homebrewInstallCommand)"
        case .fuseBackendUnavailable(let backend):
            return "\(backend.displayName) was not found on this Mac. Install it or choose another backend in Settings."
        case .fskitExtensionDisabled(let detail):
            return "Enable macFUSE in System Settings → General → Login Items & Extensions → File System Extensions, then try again. (\(detail))"
        case .windowsHibernatedOrDirty(let name, _):
            return "\(name) has an unclean NTFS journal or Windows Fast Startup metadata cache, so ntfs-3g refused a default read-write mount. For an external data drive, click “Clear Dirty State & Mount RW” below."
        case .volumeBusy(let name, _):
            return "Close any Finder windows, Terminal sessions, or apps using \(name) and try again."
        case .invalidDeviceIdentifier(let value):
            return "Refused unsafe disk identifier: \(value)"
        case .commandFailed(let code, let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "The mount command exited with code \(code)."
            }
            return "Command exited with code \(code): \(trimmed)"
        }
    }

    public var rawOutput: String? {
        switch self {
        case .fullDiskAccessRequired(let detail),
             .fskitExtensionDisabled(let detail),
             .windowsHibernatedOrDirty(_, let detail),
             .volumeBusy(_, let detail),
             .commandFailed(_, let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case .userCancelled,
             .authenticationFailed,
             .ntfs3gNotInstalled,
             .fuseBackendUnavailable,
             .invalidDeviceIdentifier:
            return nil
        }
    }

    public var logDetail: String {
        let base = errorDescription ?? title
        guard let rawOutput, !base.contains(rawOutput) else {
            return base
        }
        return "\(base)\n\nRaw output:\n\(rawOutput)"
    }
}
