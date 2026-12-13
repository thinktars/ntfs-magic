import Foundation

public enum FUSEBackend: String, CaseIterable, Identifiable, Sendable, Equatable, Hashable, Codable {
    case macFUSEFSKit
    case macFUSEVFS
    case fuseT

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .macFUSEFSKit:
            return "macFUSE (FSKit — No Kext)"
        case .macFUSEVFS:
            return "macFUSE (VFS / Kext)"
        case .fuseT:
            return "FUSE-T (NFSv4)"
        }
    }

    public var shortName: String {
        switch self {
        case .macFUSEFSKit:
            return "macFUSE FSKit"
        case .macFUSEVFS:
            return "macFUSE VFS"
        case .fuseT:
            return "FUSE-T"
        }
    }
}
