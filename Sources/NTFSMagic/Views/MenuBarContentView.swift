import AppKit
import SwiftUI
import NTFSMagicCore

struct MenuBarContentView: View {
    let store: VolumeStore

    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if store.volumes.isEmpty {
            Text("No NTFS Volumes")
        } else {
            ForEach(store.volumes) { volume in
                Menu(menuTitle(for: volume)) {
                    Button("Mount Read-Write") {
                        Task { await store.mountReadWrite(volume) }
                    }
                    .disabled(store.isBusy(volume) || volume.mountState == .readWrite)

                    Button("Show in Finder") {
                        openInFinder(volume)
                    }
                    .disabled(volume.mountPoint == nil)

                    Button("Mount Read-Only") {
                        Task { await store.mountReadOnly(volume) }
                    }
                    .disabled(store.isBusy(volume) || volume.mountState == .readOnly)

                    Divider()

                    Button("Eject") {
                        Task { await store.eject(volume) }
                    }
                    .disabled(store.isBusy(volume) || !volume.isEjectable)
                }
            }
        }

        Divider()

        Button("Open NTFS Magic") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }

        Button("Refresh Drives") {
            Task { await store.refresh() }
        }
        .disabled(store.isRefreshing)

        Divider()

        Button("Quit") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    private func menuTitle(for volume: NTFSVolume) -> String {
        let badge = store.isBusy(volume) ? "…" : volume.mountState.shortBadge
        let suffix = " (\(badge))"
        let maxNameLength = max(2, 30 - suffix.count)
        let truncatedName = ByteCountFormatting.truncatedMenuTitle(volume.volumeName, maxLength: maxNameLength)
        return "\(truncatedName)\(suffix)"
    }

    private func openInFinder(_ volume: NTFSVolume) {
        guard let mountPoint = volume.mountPoint else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: mountPoint))
    }
}
