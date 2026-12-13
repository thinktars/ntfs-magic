import AppKit
import SwiftUI
import NTFSMagicCore

struct VolumeCardView: View {
    let volume: NTFSVolume
    let isBusy: Bool
    let onMountReadWrite: () -> Void
    let onMountReadOnly: () -> Void
    let onShowInFinder: () -> Void
    let onEject: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            headerRow
            capacitySection
            metadataRow
            actionsRow
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.quinary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.separator.opacity(0.6), lineWidth: 1)
        )
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(statusAccentColor.opacity(0.14))
                    .frame(width: 34, height: 34)

                Image(systemName: driveIconName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(statusAccentColor)
            }

            Text(volume.volumeName)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 8)

            statusPill
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        if isBusy {
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("Working…")
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(.secondary.opacity(0.14))
            )
        } else {
            HStack(spacing: 5) {
                Circle()
                    .fill(statusAccentColor)
                    .frame(width: 6, height: 6)
                Text(volume.mountState.displayTitle)
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(statusAccentColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(statusAccentColor.opacity(0.14))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(statusAccentColor.opacity(0.28), lineWidth: 0.75)
            )
        }
    }

    private var capacitySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: volume.usedFraction ?? 0, total: 1.0)
                .progressViewStyle(.linear)
                .tint(capacityTint)
                .opacity(volume.usedFraction == nil ? 0.35 : 1.0)

            Text(
                ByteCountFormatting.capacitySummary(
                    totalBytes: volume.totalBytes,
                    usedBytes: volume.usedBytes,
                    freeBytes: volume.freeBytes
                )
            )
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }

    private var metadataRow: some View {
        Text(metadataLine)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(metadataLine)
    }

    private var actionsRow: some View {
        HStack(spacing: 8) {
            if volume.mountState == .readWrite {
                Button(action: onShowInFinder) {
                    Label("Show in Finder", systemImage: "folder")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isBusy || volume.mountPoint == nil)
            } else {
                Button(action: onMountReadWrite) {
                    Label("Mount Read-Write", systemImage: "lock.open")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isBusy)
            }

            Button(action: onEject) {
                Label("Eject", systemImage: "eject")
            }
            .buttonStyle(.bordered)
            .disabled(isBusy || !volume.isEjectable)

            Spacer(minLength: 8)

            Menu {
                Button {
                    onMountReadOnly()
                } label: {
                    Label("Mount Read-Only", systemImage: "lock")
                }
                .disabled(isBusy || volume.mountState == .readOnly)

                Button {
                    onShowInFinder()
                } label: {
                    Label("Show in Finder", systemImage: "folder")
                }
                .disabled(volume.mountPoint == nil)

                Divider()

                Button {
                    if let mountPoint = volume.mountPoint {
                        copyToPasteboard(mountPoint)
                    }
                } label: {
                    Label("Copy Mount Path", systemImage: "doc.on.doc")
                }
                .disabled(volume.mountPoint == nil)

                Button {
                    copyToPasteboard(volume.deviceNode)
                } label: {
                    Label("Copy Device Node", systemImage: "terminal")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More Actions")
            .accessibilityLabel("More Actions for \(volume.volumeName)")
        }
    }

    private var driveIconName: String {
        if volume.isInternal {
            return volume.mountState == .unmounted ? "internaldrive" : "internaldrive.fill"
        }
        switch volume.mountState {
        case .readWrite:
            return "externaldrive.fill.badge.checkmark"
        case .readOnly:
            return "externaldrive.fill"
        case .unmounted:
            return "externaldrive"
        }
    }

    private var statusAccentColor: Color {
        switch volume.mountState {
        case .readWrite:
            return .green
        case .readOnly:
            return .orange
        case .unmounted:
            return .secondary
        }
    }

    private var capacityTint: Color {
        guard let fraction = volume.usedFraction else {
            return .secondary
        }
        if fraction >= 0.9 {
            return .red
        }
        if fraction >= 0.8 {
            return .orange
        }
        return .accentColor
    }

    private var metadataLine: String {
        var parts: [String] = [volume.bsdName]
        if let busProtocol = volume.busProtocol, !busProtocol.isEmpty {
            parts.append(busProtocol)
        }
        if let mountPoint = volume.mountPoint, !mountPoint.isEmpty {
            parts.append(mountPoint)
        }
        if let fsType = volume.activeFilesystemType, !fsType.isEmpty {
            parts.append(fsType)
        }
        return parts.joined(separator: " • ")
    }

    private func copyToPasteboard(_ value: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
    }
}
