import SwiftUI
import NTFSMagicCore

struct SettingsView: View {
    let store: VolumeStore

    @AppStorage("fuseBackend") private var fuseBackendRaw: String = FUSEBackend.macFUSEFSKit.rawValue
    @AppStorage("windowsNames") private var windowsNames: Bool = true
    @AppStorage("noAppleDouble") private var noAppleDouble: Bool = true
    @AppStorage("customNTFS3GPath") private var customNTFS3GPath: String = ""
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra: Bool = true

    private var selectedBackendBinding: Binding<FUSEBackend> {
        Binding(
            get: { FUSEBackend(rawValue: fuseBackendRaw) ?? .macFUSEFSKit },
            set: { fuseBackendRaw = $0.rawValue }
        )
    }

    var body: some View {
        Form {
            Section("FUSE Backend") {
                Picker("Backend", selection: selectedBackendBinding) {
                    ForEach(FUSEBackend.allCases) { backend in
                        Text(backend.displayName).tag(backend)
                    }
                }

                ForEach(FUSEBackend.allCases) { backend in
                    LabeledContent(backend.shortName) {
                        backendAvailabilityBadge(for: backend)
                    }
                }
            }

            Section("Mount Safety") {
                Toggle("Enforce Windows-safe filenames (windows_names)", isOn: $windowsNames)
                Toggle("Prevent AppleDouble ._ files (noappledouble)", isOn: $noAppleDouble)
            }

            Section("ntfs-3g Binary") {
                TextField("Custom Path", text: $customNTFS3GPath, prompt: Text("Auto-detect"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        syncOptionsToStore()
                        Task { await store.refreshEnvironment() }
                    }

                LabeledContent("Detected") {
                    HStack(spacing: 8) {
                        Text(store.dependencyStatus.ntfs3gPath ?? "Not found")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(store.dependencyStatus.ntfs3gPath == nil ? .orange : .secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)

                        Button("Re-check") {
                            syncOptionsToStore()
                            Task { await store.refreshEnvironment() }
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section("Interface") {
                Toggle("Show in menu bar", isOn: $showMenuBarExtra)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 340)
        .onAppear {
            syncOptionsToStore()
        }
        .onChange(of: fuseBackendRaw) { _, _ in
            syncOptionsToStore()
        }
        .onChange(of: windowsNames) { _, _ in
            syncOptionsToStore()
        }
        .onChange(of: noAppleDouble) { _, _ in
            syncOptionsToStore()
        }
        .onChange(of: customNTFS3GPath) { _, _ in
            syncOptionsToStore()
        }
    }

    private func backendAvailabilityBadge(for backend: FUSEBackend) -> some View {
        let available = store.dependencyStatus.isBackendAvailable(backend)
        let detail = versionSuffix(for: backend)
        let title: String
        let color: Color

        if available {
            title = "Available\(detail)"
            color = .green
        } else if backend == .macFUSEFSKit && store.dependencyStatus.macFUSEInstalled {
            title = "FSKit Missing\(detail)"
            color = .orange
        } else {
            title = "Not Found"
            color = .secondary
        }

        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(color.opacity(0.14))
        )
    }

    private func versionSuffix(for backend: FUSEBackend) -> String {
        switch backend {
        case .macFUSEFSKit, .macFUSEVFS:
            guard let version = store.dependencyStatus.macFUSEVersion, !version.isEmpty else {
                return ""
            }
            return " (\(version))"
        case .fuseT:
            return ""
        }
    }

    private func syncOptionsToStore() {
        let updated = MountOptions(
            backend: FUSEBackend(rawValue: fuseBackendRaw) ?? .macFUSEFSKit,
            windowsNames: windowsNames,
            noAppleDouble: noAppleDouble,
            customNTFS3GPath: customNTFS3GPath.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        if store.options != updated {
            store.options = updated
        }
    }
}
