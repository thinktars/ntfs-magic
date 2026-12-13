import Darwin
import Foundation
import NTFSMagicCore

struct SystemEnvironmentChecker: EnvironmentChecking, Sendable {
    private static let defaultNTFS3GSearchPaths: [String] = [
        "/opt/homebrew/bin/ntfs-3g",
        "/opt/homebrew/sbin/ntfs-3g",
        "/usr/local/bin/ntfs-3g",
        "/usr/local/sbin/ntfs-3g"
    ]

    private static let macFUSEBundlePath = "/Library/Filesystems/macfuse.fs"
    private static let macFUSEInfoPlistPath = "/Library/Filesystems/macfuse.fs/Contents/Info.plist"
    private static let macFUSEFSKitExtensionsPath =
        "/Library/Filesystems/macfuse.fs/Contents/Resources/macfuse.app/Contents/Extensions"
    private static let fuseTDylibPath = "/usr/local/lib/libfuse-t.dylib"
    private static let fuseTSupportPath = "/Library/Application Support/fuse-t"

    init() {}

    func checkDependencies(customNTFS3GPath: String) async -> DependencyStatus {
        let fileManager = FileManager.default

        let ntfs3gPath = locateNTFS3G(
            customOverride: customNTFS3GPath,
            fileManager: fileManager
        )

        let macFUSEInstalled = fileManager.fileExists(atPath: Self.macFUSEBundlePath)
        let macFUSEVersion = macFUSEInstalled ? readMacFUSEVersion() : nil
        let macFUSEFSKitBundlePresent = macFUSEInstalled
            && hasFSKitExtensionBundle(fileManager: fileManager)
        let fuseTInstalled = fileManager.fileExists(atPath: Self.fuseTDylibPath)
            || fileManager.fileExists(atPath: Self.fuseTSupportPath)
        let hasFullDiskAccess = probeFullDiskAccess()

        return DependencyStatus(
            ntfs3gPath: ntfs3gPath,
            macFUSEInstalled: macFUSEInstalled,
            macFUSEVersion: macFUSEVersion,
            macFUSEFSKitBundlePresent: macFUSEFSKitBundlePresent,
            fuseTInstalled: fuseTInstalled,
            hasFullDiskAccess: hasFullDiskAccess
        )
    }

    private func locateNTFS3G(
        customOverride: String,
        fileManager: FileManager
    ) -> String? {
        var candidates: [String] = []

        let trimmedOverride = customOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedOverride.isEmpty {
            let expanded = (trimmedOverride as NSString).expandingTildeInPath
            candidates.append(expanded)
        }

        // Prefer our bundled FSKit-patched ntfs-3g inside NTFSMagic.app/Contents/MacOS
        if let execURL = Bundle.main.executableURL {
            let bundled = execURL
                .deletingLastPathComponent()
                .appendingPathComponent("ntfs-3g-fskit")
                .path
            candidates.append(bundled)
        }

        candidates.append(contentsOf: Self.defaultNTFS3GSearchPaths)

        for path in candidates {
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: path, isDirectory: &isDirectory),
               !isDirectory.boolValue,
               fileManager.isExecutableFile(atPath: path) {
                return path
            }
        }

        return nil
    }

    private func readMacFUSEVersion() -> String? {
        let url = URL(fileURLWithPath: Self.macFUSEInfoPlistPath)
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data,
                  options: [],
                  format: nil
              ) as? [String: Any],
              let version = plist["CFBundleShortVersionString"] as? String else {
            return nil
        }

        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func hasFSKitExtensionBundle(fileManager: FileManager) -> Bool {
        guard let entries = try? fileManager.contentsOfDirectory(
            atPath: Self.macFUSEFSKitExtensionsPath
        ) else {
            return false
        }

        return entries.contains { entry in
            entry.lowercased().hasSuffix(".appex")
        }
    }

    private func probeFullDiskAccess() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let probePaths = [
            "\(home)/Library/Application Support/com.apple.TCC/TCC.db",
            "\(home)/Library/Safari/Bookmarks.plist",
            "\(home)/Library/Messages/chat.db"
        ]

        var sawExistingProbe = false
        for path in probePaths {
            let fd = Darwin.open(path, O_RDONLY)
            if fd >= 0 {
                Darwin.close(fd)
                return true
            }
            if errno != ENOENT {
                sawExistingProbe = true
            }
        }
        return !sawExistingProbe
    }
}
