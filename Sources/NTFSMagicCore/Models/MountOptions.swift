import Foundation

public struct MountOptions: Sendable, Equatable, Hashable, Codable {
    public var backend: FUSEBackend
    public var windowsNames: Bool
    public var noAppleDouble: Bool
    public var customNTFS3GPath: String

    public init(
        backend: FUSEBackend = .macFUSEFSKit,
        windowsNames: Bool = true,
        noAppleDouble: Bool = true,
        customNTFS3GPath: String = ""
    ) {
        self.backend = backend
        self.windowsNames = windowsNames
        self.noAppleDouble = noAppleDouble
        self.customNTFS3GPath = customNTFS3GPath
    }
}
