import AppKit
import SwiftUI
import NTFSMagicCore

struct ContentView: View {
    let store: VolumeStore

    @State private var isShowingLogSheet = false
    @State private var pendingDirtyRecoveryVolume: NTFSVolume?

    private var needsSetupBanner: Bool {
        !store.dependencyStatus.isReady(for: store.options.backend)
    }

    var body: some View {
        VStack(spacing: 0) {
            if needsSetupBanner || store.lastError != nil {
                VStack(spacing: 10) {
                    if needsSetupBanner {
                        SetupBannerView(
                            dependencyStatus: store.dependencyStatus,
                            selectedBackend: store.options.backend,
                            onRecheck: {
                                Task { await store.refreshEnvironment() }
                            }
                        )
                    }

                    if let error = store.lastError {
                        errorBanner(for: error)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 4)
            }

            mainContent

            Divider()
                .overlay(BrandTheme.cardBorder)

            footerBar
        }
        .background(BrandTheme.canvasBackground)
        .frame(minWidth: 500, minHeight: 380)
        .navigationTitle("")
        .toolbar {
            brandToolbarItem

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task { await store.refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(store.isRefreshing)
                .help("Refresh Connected Drives (⌘R)")

                Button {
                    isShowingLogSheet = true
                } label: {
                    Label("Log", systemImage: "doc.text.magnifyingglass")
                }
                .keyboardShortcut("l", modifiers: .command)
                .help("View Operation Log (⌘L)")

                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Settings (⌘,)")
            }
        }
        .sheet(isPresented: $isShowingLogSheet) {
            LogSheetView(store: store)
                .tint(BrandTheme.cobalt)
        }
        .confirmationDialog(
            "Clear Dirty NTFS State?",
            isPresented: Binding(
                get: { pendingDirtyRecoveryVolume != nil },
                set: { if !$0 { pendingDirtyRecoveryVolume = nil } }
            ),
            presenting: pendingDirtyRecoveryVolume
        ) { volume in
            Button("Clear Dirty State & Mount Read-Write") {
                pendingDirtyRecoveryVolume = nil
                Task { await store.mountReadWrite(volume, recoverDirtyVolume: true) }
            }
            Button("Cancel", role: .cancel) {
                pendingDirtyRecoveryVolume = nil
            }
        } message: { volume in
            Text("This runs ntfsfix -d and mounts \(volume.volumeName) with remove_hiberfile. It is safe for external data drives, but discards any saved Windows hibernation state on a Windows boot drive.")
        }
    }

    @ToolbarContentBuilder
    private var brandToolbarItem: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .navigation) {
                BrandWordmarkView(size: 16)
                    .padding(.leading, 2)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .navigation) {
                BrandWordmarkView(size: 16)
                    .padding(.leading, 2)
            }
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        if store.volumes.isEmpty {
            VStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(BrandTheme.cardBackground)
                        .frame(width: 60, height: 60)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(BrandTheme.cardBorder, lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.05), radius: 10, y: 4)

                    Image(systemName: "externaldrive")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(BrandTheme.cobalt)
                }

                VStack(spacing: 6) {
                    Text("No Windows Drives Connected")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(BrandTheme.inkPrimary)

                    Text("Plug in an external NTFS drive and it will appear here automatically.")
                        .font(.system(size: 13))
                        .foregroundStyle(BrandTheme.inkSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }

                Button("Refresh Drives") {
                    Task { await store.refresh() }
                }
                .buttonStyle(BrandSecondaryButtonStyle())
                .disabled(store.isRefreshing)
                .padding(.top, 2)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(store.volumes) { volume in
                        VolumeCardView(
                            volume: volume,
                            isBusy: store.isBusy(volume),
                            onMountReadWrite: {
                                Task { await store.mountReadWrite(volume) }
                            },
                            onMountReadOnly: {
                                Task { await store.mountReadOnly(volume) }
                            },
                            onShowInFinder: {
                                openInFinder(volume)
                            },
                            onEject: {
                                Task { await store.eject(volume) }
                            }
                        )
                    }
                }
                .padding(18)
            }
        }
    }

    private func errorBanner(for error: MountError) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .foregroundStyle(.red)
                    .imageScale(.medium)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 3) {
                    Text(error.title)
                        .font(.subheadline.weight(.semibold))

                    if let description = error.errorDescription {
                        Text(description)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    store.dismissError()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(4)
                }
                .buttonStyle(.plain)
                .help("Dismiss")
                .accessibilityLabel("Dismiss Error")
            }

            HStack(spacing: 8) {
                if case .fullDiskAccessRequired = error {
                    Button("Open Full Disk Access Settings") {
                        openFullDiskAccessSettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("Reveal App in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if case .fskitExtensionDisabled = error {
                    Button("Open System Settings") {
                        openLoginItemsSettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if case .windowsHibernatedOrDirty = error, let volume = store.lastErrorVolume {
                    Button("Clear Dirty State & Mount RW") {
                        pendingDirtyRecoveryVolume = volume
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(store.isBusy(volume))

                    if volume.mountState == .unmounted {
                        Button("Mount Read-Only") {
                            Task { await store.mountReadOnly(volume) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(store.isBusy(volume))
                    }
                }

                if case .volumeBusy = error, let volume = store.lastErrorVolume {
                    Button("Retry") {
                        Task { await store.mountReadWrite(volume) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.isBusy(volume))
                }

                Button("View Log") {
                    isShowingLogSheet = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.red.opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.red.opacity(0.24), lineWidth: 1)
        )
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(needsSetupBanner ? BrandTheme.amberBar : BrandTheme.emerald)
                .frame(width: 7, height: 7)

            Text(needsSetupBanner ? "Setup Needed" : "Ready")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(BrandTheme.inkSecondary)

            Text("·")
                .font(.system(size: 12))
                .foregroundStyle(BrandTheme.inkSecondary.opacity(0.55))

            Text(store.options.backend.shortName)
                .font(.system(size: 12))
                .foregroundStyle(BrandTheme.inkSecondary.opacity(0.85))

            Spacer()

            if store.isRefreshing {
                ProgressView()
                    .controlSize(.mini)
            }

            Text(volumeCountSummary)
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(BrandTheme.inkSecondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(BrandTheme.barBackground)
    }

    private var volumeCountSummary: String {
        switch store.volumes.count {
        case 0:
            return "No drives connected"
        case 1:
            return "1 drive connected"
        case let count:
            return "\(count) drives connected"
        }
    }

    private func openInFinder(_ volume: NTFSVolume) {
        guard let mountPoint = volume.mountPoint else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: mountPoint))
    }

    private func openFullDiskAccessSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func openLoginItemsSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
