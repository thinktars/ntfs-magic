import Foundation

public struct LogEntry: Identifiable, Sendable, Equatable, Hashable {
    public enum Level: String, Sendable, Equatable, Hashable {
        case info
        case success
        case warning
        case error
    }

    public let id: UUID
    public let timestamp: Date
    public let level: Level
    public let title: String
    public let detail: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        level: Level,
        title: String,
        detail: String = ""
    ) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.title = title
        self.detail = detail
    }
}
