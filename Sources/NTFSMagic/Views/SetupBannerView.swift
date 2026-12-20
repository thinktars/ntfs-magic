import AppKit
import SwiftUI
import NTFSMagicCore

struct SetupBannerView: View {
    let dependencyStatus: DependencyStatus
    let selectedBackend: FUSEBackend
    let onRecheck: () -> Void

    @State private var didCopyCommand = false
    @State private var resetCopyTask: Task<Void, Never>?

    private var isNTFS3GMissing: Bool {
        dependencyStatus.ntfs3gPath == nil
    }

    private var isBackendUnavailable: Bool {
        !dependencyStatus.isBackendAvailable(selectedBackend)
    }

    private var isMissingFullDiskAccess: Bool {
        !dependencyStatus.hasFullDiskAccess
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isMissingFullDiskAccess {
                fullDiskAccessSection
            }

            if isMissingFullDiskAccess && (isNTFS3GMissing || isBackendUnavailable) {
                Divider()
            }

            if isNTFS3GMissing {
                ntfs3gMissingSection
            }

            if isNTFS3GMissing && isBackendUnavailable {
                Divider()
            }

            if isBackendUnavailable {
                backendUnavailableSection
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(BrandTheme.amberSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(BrandTheme.amber.opacity(0.24), lineWidth: 1)
        )
        .onDisappear {
            resetCopyTask?.cancel()
            resetCopyTask = nil
        }
    }

    private var fullDiskAccessSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(BrandTheme.amber)
                    .imageScale(.medium)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 3) {
                    Text("One-Time Setup: Grant Full Disk Access")
                        .font(.subheadline.weight(.semibold))
                    Text("macOS requires Full Disk Access so NTFS Magic can open raw external NTFS disk devices (/dev/disk*). Add NTFSMagic.app in Privacy & Security → Full Disk Access, then quit and reopen the app.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Button("Open Full Disk Access Settings") {
                    openFullDiskAccessSettings()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Reveal App in Finder") {
                    revealAppInFinder()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Re-check", action: onRecheck)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    private var ntfs3gMissingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .foregroundStyle(.orange)
                    .imageScale(.medium)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 3) {
                    Text("ntfs-3g Is Required for Write Access")
                        .font(.subheadline.weight(.semibold))
                    Text("Install ntfs-3g via Homebrew in Terminal, then click Re-check.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text(DependencyStatus.homebrewInstallCommand)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.quinary)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(.separator.opacity(0.5), lineWidth: 1)
                )

            HStack(spacing: 8) {
                Button {
                    copyInstallCommand()
                } label: {
                    Label(
                        didCopyCommand ? "Copied" : "Copy Command",
                        systemImage: didCopyCommand ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Re-check", action: onRecheck)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

    private var backendUnavailableSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .imageScale(.medium)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(selectedBackend.shortName) Unavailable")
                        .font(.subheadline.weight(.semibold))
                    Text(backendUnavailableMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                SettingsLink {
                    Text("Open Settings")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if selectedBackend == .macFUSEFSKit {
                    Button("Open Extensions Settings") {
                        openExtensionsSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if !isNTFS3GMissing {
                    Button("Re-check", action: onRecheck)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
        }
    }

    private var backendUnavailableMessage: String {
        switch selectedBackend {
        case .macFUSEFSKit:
            if !dependencyStatus.macFUSEInstalled {
                return "macFUSE 5 is not installed on this Mac. Install macFUSE or choose another FUSE backend in Settings."
            }
            return "macFUSE is installed, but its FSKit extension bundle was not detected. Enable macFUSE in System Settings or switch backends in Settings."
        case .macFUSEVFS:
            return "macFUSE was not detected on this Mac. Install macFUSE or switch to another backend in Settings."
        case .fuseT:
            return "FUSE-T was not detected on this Mac. Install FUSE-T or switch to another backend in Settings."
        }
    }

    private func copyInstallCommand() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(DependencyStatus.homebrewInstallCommand, forType: .string)

        didCopyCommand = true
        resetCopyTask?.cancel()
        resetCopyTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            didCopyCommand = false
        }
    }

    private func openFullDiskAccessSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    private func openExtensionsSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
