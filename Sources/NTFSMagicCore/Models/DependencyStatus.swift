import Foundation

public struct DependencyStatus: Sendable, Equatable, Hashable {
    public let ntfs3gPath: String?
    public let macFUSEInstalled: Bool
    public let macFUSEVersion: String?
    public let macFUSEFSKitBundlePresent: Bool
    public let fuseTInstalled: Bool
    public let hasFullDiskAccess: Bool

    public init(
        ntfs3gPath: String? = nil,
        macFUSEInstalled: Bool = false,
        macFUSEVersion: String? = nil,
        macFUSEFSKitBundlePresent: Bool = false,
        fuseTInstalled: Bool = false,
        hasFullDiskAccess: Bool = true
    ) {
        self.ntfs3gPath = ntfs3gPath
        self.macFUSEInstalled = macFUSEInstalled
        self.macFUSEVersion = macFUSEVersion
        self.macFUSEFSKitBundlePresent = macFUSEFSKitBundlePresent
        self.fuseTInstalled = fuseTInstalled
        self.hasFullDiskAccess = hasFullDiskAccess
    }

    public func isBackendAvailable(_ backend: FUSEBackend) -> Bool {
        switch backend {
        case .macFUSEFSKit:
            return macFUSEInstalled && macFUSEFSKitBundlePresent
        case .macFUSEVFS:
            return macFUSEInstalled
        case .fuseT:
            return fuseTInstalled
        }
    }

    public func isReady(for backend: FUSEBackend) -> Bool {
        ntfs3gPath != nil && isBackendAvailable(backend) && hasFullDiskAccess
    }

    public static let homebrewInstallCommand = "brew tap gromgit/homebrew-fuse && brew trust --formula gromgit/fuse/ntfs-3g-mac && brew install gromgit/fuse/ntfs-3g-mac"
}
