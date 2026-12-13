import Foundation

public enum MountError: Error, Sendable, Equatable, Hashable, LocalizedError {
    case userCancelled
    case ntfs3gNotInstalled
    case fuseBackendUnavailable(FUSEBackend)
    case fskitExtensionDisabled(detail: String)
    case windowsHibernatedOrDirty(volumeName: String)
    case volumeBusy(volumeName: String)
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
        case .ntfs3gNotInstalled:
            return "ntfs-3g Not Installed"
        case .fuseBackendUnavailable(let backend):
            return "\(backend.shortName) Unavailable"
        case .fskitExtensionDisabled:
            return "File System Extension Disabled"
        case .windowsHibernatedOrDirty(let name):
            return "\(name) Was Hibernated by Windows"
        case .volumeBusy(let name):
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
        case .ntfs3gNotInstalled:
            return "Install ntfs-3g via Homebrew to enable NTFS write access: \(DependencyStatus.homebrewInstallCommand)"
        case .fuseBackendUnavailable(let backend):
            return "\(backend.displayName) was not found on this Mac. Install it or choose another backend in Settings."
        case .fskitExtensionDisabled(let detail):
            return "Enable macFUSE in System Settings → General → Login Items & Extensions → File System Extensions, then try again. (\(detail))"
        case .windowsHibernatedOrDirty(let name):
            return "Refused to mount \(name) read-write to protect your data. Windows Fast Startup or hibernation left the NTFS journal dirty. Boot Windows and perform a full Restart or Shut Down with Fast Startup off."
        case .volumeBusy(let name):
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
}
