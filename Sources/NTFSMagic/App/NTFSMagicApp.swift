import AppKit
import SwiftUI
import NTFSMagicCore

@MainActor
@Observable
final class AppCoordinator {
    let store: VolumeStore
    private let monitor: DiskArbitrationMonitor
    private var hasStarted = false

    init() {
        let defaults = UserDefaults.standard
        let backendRaw = defaults.string(forKey: "fuseBackend") ?? FUSEBackend.macFUSEFSKit.rawValue
        let backend = FUSEBackend(rawValue: backendRaw) ?? .macFUSEFSKit
        let windowsNames = defaults.object(forKey: "windowsNames") as? Bool ?? true
        let noAppleDouble = defaults.object(forKey: "noAppleDouble") as? Bool ?? true
        let customPath = (defaults.string(forKey: "customNTFS3GPath") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let options = MountOptions(
            backend: backend,
            windowsNames: windowsNames,
            noAppleDouble: noAppleDouble,
            customNTFS3GPath: customPath
        )

        let volumeStore = VolumeStore(
            discovery: SystemDiskDiscovery(),
            mountController: SystemMountController(),
            environmentChecker: SystemEnvironmentChecker(),
            options: options
        )
        self.store = volumeStore
        let daMonitor = DiskArbitrationMonitor { [weak volumeStore] in
            Task { @MainActor in
                await volumeStore?.refresh()
            }
        }
        self.monitor = daMonitor
        volumeStore.onProtectedBSDNamesChanged = { [weak daMonitor] protectedNames in
            daMonitor?.setProtectedReadWriteBSDNames(protectedNames)
        }
    }

    func startIfNeeded() async {
        guard !hasStarted else { return }
        hasStarted = true
        monitor.start()
        await store.refresh()
    }
}

@main
struct NTFSMagicApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var coordinator = AppCoordinator()
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra: Bool = true

    init() {
        BrandTheme.registerFonts()
    }

    var body: some Scene {
        WindowGroup("NTFS Magic", id: "main") {
            ContentView(store: coordinator.store)
                .tint(BrandTheme.cobalt)
                .task {
                    await coordinator.startIfNeeded()
                }
        }
        .defaultSize(width: 560, height: 460)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra("NTFS Magic", systemImage: "externaldrive.fill", isInserted: $showMenuBarExtra) {
            MenuBarContentView(store: coordinator.store)
                .task {
                    await coordinator.startIfNeeded()
                }
        }

        Settings {
            SettingsView(store: coordinator.store)
                .tint(BrandTheme.cobalt)
        }
    }
}
