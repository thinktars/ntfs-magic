import Foundation

public enum MountState: String, Sendable, Equatable, Hashable, Codable {
    case readWrite
    case readOnly
    case unmounted

    public var displayTitle: String {
        switch self {
        case .readWrite:
            return "Read & Write"
        case .readOnly:
            return "Read-Only"
        case .unmounted:
            return "Not Mounted"
        }
    }

    public var shortBadge: String {
        switch self {
        case .readWrite:
            return "RW"
        case .readOnly:
            return "RO"
        case .unmounted:
            return "Off"
        }
    }
}
