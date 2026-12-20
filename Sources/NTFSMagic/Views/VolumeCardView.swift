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

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow
            capacitySection
            actionsRow
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(BrandTheme.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(BrandTheme.cardBorder, lineWidth: 1)
        )
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.045),
            radius: colorScheme == .dark ? 8 : 10,
            y: 3
        )
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(statusSurfaceColor)
                    .frame(width: 40, height: 40)

                Image(systemName: driveIconName)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(statusForegroundColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(volume.volumeName)
                    .font(.system(size: 17, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(BrandTheme.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(metadataLine)
                    .font(.system(size: 11.5))
                    .foregroundStyle(BrandTheme.inkSecondary.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(metadataLine)
            }

            Spacer(minLength: 8)

            statusPill
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        if isBusy {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text("Working…")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(BrandTheme.inkSecondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(BrandTheme.trackBackground)
            )
        } else {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 6.5, height: 6.5)
                Text(statusDisplayTitle)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(statusForegroundColor)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(statusSurfaceColor)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(statusForegroundColor.opacity(0.24), lineWidth: 0.75)
            )
        }
    }

    private var capacitySection: some View {
        VStack(alignment: .leading, spacing: 7) {
            GeometryReader { proxy in
                let fraction = min(max(volume.usedFraction ?? 0, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(BrandTheme.trackBackground)

                    if volume.usedFraction != nil {
                        Capsule(style: .continuous)
                            .fill(capacityTint)
                            .frame(width: max(fraction > 0 ? 8 : 0, proxy.size.width * fraction))
                    }
                }
            }
            .frame(height: 8)
            .opacity(volume.usedFraction == nil ? 0.45 : 1.0)

            Text(
                ByteCountFormatting.capacitySummary(
                    totalBytes: volume.totalBytes,
                    usedBytes: volume.usedBytes,
                    freeBytes: volume.freeBytes
                )
            )
            .font(.system(size: 12.5))
            .monospacedDigit()
            .foregroundStyle(BrandTheme.inkSecondary)
        }
    }

    private var actionsRow: some View {
        HStack(spacing: 10) {
            if volume.mountState == .readWrite {
                Button(action: onShowInFinder) {
                    Label("Show in Finder", systemImage: "folder")
                }
                .buttonStyle(BrandPrimaryButtonStyle())
                .disabled(isBusy || volume.mountPoint == nil)
            } else {
                Button(action: onMountReadWrite) {
                    Label("Enable Read & Write", systemImage: "lock.open")
                }
                .buttonStyle(BrandPrimaryButtonStyle())
                .disabled(isBusy)
            }

            Button(action: onEject) {
                Label("Eject", systemImage: "eject")
            }
            .buttonStyle(BrandSecondaryButtonStyle())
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
                    .font(.system(size: 17))
                    .foregroundStyle(BrandTheme.inkSecondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More Actions")
            .accessibilityLabel("More Actions for \(volume.volumeName)")
        }
        .padding(.top, 2)
    }

    private var driveIconName: String {
        if volume.isInternal {
            return volume.mountState == .unmounted ? "internaldrive" : "internaldrive.fill"
        }
        switch volume.mountState {
        case .readWrite:
            return "externaldrive.badge.checkmark"
        case .readOnly:
            return "externaldrive"
        case .unmounted:
            return "externaldrive"
        }
    }

    private var statusDisplayTitle: String {
        switch volume.mountState {
        case .readWrite:
            return "Read & Write"
        case .readOnly:
            return "Read-Only"
        case .unmounted:
            return "Unmounted"
        }
    }

    private var statusForegroundColor: Color {
        switch volume.mountState {
        case .readWrite:
            return BrandTheme.emerald
        case .readOnly:
            return BrandTheme.amber
        case .unmounted:
            return BrandTheme.inkSecondary
        }
    }

    private var statusDotColor: Color {
        switch volume.mountState {
        case .readWrite:
            return BrandTheme.emerald
        case .readOnly:
            return BrandTheme.amberBar
        case .unmounted:
            return BrandTheme.inkSecondary
        }
    }

    private var statusSurfaceColor: Color {
        switch volume.mountState {
        case .readWrite:
            return BrandTheme.emeraldSurface
        case .readOnly:
            return BrandTheme.amberSurface
        case .unmounted:
            return BrandTheme.trackBackground
        }
    }

    private var capacityTint: Color {
        guard let fraction = volume.usedFraction else {
            return BrandTheme.inkSecondary
        }
        if fraction >= 0.9 {
            return .red
        }
        if volume.mountState == .readWrite {
            return BrandTheme.emerald
        }
        if volume.mountState == .readOnly {
            return BrandTheme.amberBar
        }
        return BrandTheme.cobalt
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
