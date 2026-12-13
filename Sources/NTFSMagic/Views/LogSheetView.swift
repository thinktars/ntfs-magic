import AppKit
import SwiftUI
import NTFSMagicCore

struct LogSheetView: View {
    let store: VolumeStore

    @Environment(\.dismiss) private var dismiss
    @State private var didCopyAll = false
    @State private var resetCopyTask: Task<Void, Never>?

    private var orderedLogs: [LogEntry] {
        store.logs.reversed().sorted { $0.timestamp > $1.timestamp }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
        .frame(width: 540, height: 380)
        .onDisappear {
            resetCopyTask?.cancel()
            resetCopyTask = nil
        }
    }

    private var header: some View {
        HStack {
            Text("Operation Log")
                .font(.headline)
            Spacer()
            Text(entryCountLabel)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var content: some View {
        if orderedLogs.isEmpty {
            ContentUnavailableView(
                "No Log Entries",
                systemImage: "doc.text",
                description: Text("Mount, unmount, and eject operations will appear here.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(orderedLogs) { entry in
                        logRow(entry)
                    }
                }
                .padding(14)
            }
        }
    }

    private func logRow(_ entry: LogEntry) -> some View {
        let trimmedDetail = entry.detail.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                levelBadge(entry.level)

                Text(entry.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)

                Spacer(minLength: 8)

                Text(entry.timestamp, format: .dateTime.hour().minute().second())
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            if !trimmedDetail.isEmpty {
                Text(trimmedDetail)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(.background.opacity(0.65))
                    )
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.quinary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(.separator.opacity(0.5), lineWidth: 1)
        )
    }

    private func levelBadge(_ level: LogEntry.Level) -> some View {
        let label: String
        let color: Color
        switch level {
        case .info:
            label = "INFO"
            color = .blue
        case .success:
            label = "OK"
            color = .green
        case .warning:
            label = "WARN"
            color = .orange
        case .error:
            label = "ERROR"
            color = .red
        }

        return Text(label)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule(style: .continuous)
                    .fill(color.opacity(0.14))
            )
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                copyAllLogs()
            } label: {
                Label(
                    didCopyAll ? "Copied" : "Copy All",
                    systemImage: didCopyAll ? "checkmark" : "doc.on.doc"
                )
            }
            .disabled(orderedLogs.isEmpty)

            Button("Clear", role: .destructive) {
                store.clearLogs()
            }
            .disabled(orderedLogs.isEmpty)

            Spacer()

            Button("Done") {
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var entryCountLabel: String {
        let count = orderedLogs.count
        return count == 1 ? "1 entry" : "\(count) entries"
    }

    private func copyAllLogs() {
        let formatter = ISO8601DateFormatter()
        let body = orderedLogs.map { entry in
            let timestamp = formatter.string(from: entry.timestamp)
            let header = "[\(timestamp)] [\(entry.level.rawValue.uppercased())] \(entry.title)"
            let detail = entry.detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return detail.isEmpty ? header : "\(header)\n\(detail)"
        }.joined(separator: "\n\n")

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(body, forType: .string)

        didCopyAll = true
        resetCopyTask?.cancel()
        resetCopyTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            didCopyAll = false
        }
    }
}
