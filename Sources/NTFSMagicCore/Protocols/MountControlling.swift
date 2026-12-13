import Foundation

public struct CommandOutcome: Sendable, Equatable {
    public let commandSummary: String
    public let output: String

    public init(commandSummary: String, output: String) {
        self.commandSummary = commandSummary
        self.output = output
    }
}

public protocol MountControlling: Sendable {
    func mountReadWrite(
        volume: NTFSVolume,
        ntfs3gPath: String,
        options: MountOptions,
        uid: UInt32,
        gid: UInt32,
        recoverDirtyVolume: Bool
    ) async throws -> CommandOutcome

    func mountReadOnly(volume: NTFSVolume) async throws -> CommandOutcome

    func eject(volume: NTFSVolume) async throws -> CommandOutcome
}
