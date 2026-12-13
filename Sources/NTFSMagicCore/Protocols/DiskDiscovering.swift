import Foundation

public protocol DiskDiscovering: Sendable {
    func discoverVolumes() async throws -> [NTFSVolume]
}
