import Foundation

enum ByteCountFormatting {
    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func capacitySummary(totalBytes: Int64, usedBytes: Int64?, freeBytes: Int64?) -> String {
        guard let usedBytes, let freeBytes else {
            return "\(format(totalBytes)) total"
        }
        return "\(format(usedBytes)) used of \(format(totalBytes)) • \(format(freeBytes)) free"
    }

    static func truncatedMenuTitle(_ text: String, maxLength: Int = 24) -> String {
        guard text.count > maxLength, maxLength > 1 else { return text }
        let prefixCount = maxLength - 1
        return String(text.prefix(prefixCount)) + "…"
    }
}
