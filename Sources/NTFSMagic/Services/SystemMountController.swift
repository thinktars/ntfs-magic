import Foundation
import NTFSMagicCore

struct SystemMountController: MountControlling, Sendable {
    private let processRunner: ProcessRunner

    init(processRunner: ProcessRunner = ProcessRunner()) {
        self.processRunner = processRunner
    }

    func mountReadWrite(
        volume: NTFSVolume,
        ntfs3gPath: String,
        options: MountOptions,
        uid: UInt32,
        gid: UInt32,
        recoverDirtyVolume: Bool
    ) async throws -> CommandOutcome {
        let existingEntries = Set((try? FileManager.default.contentsOfDirectory(atPath: "/Volumes")) ?? [])

        let shellScript = try MountCommandBuilder.buildElevatedReadWriteScript(
            volume: volume,
            ntfs3gPath: ntfs3gPath,
            options: options,
            uid: uid,
            gid: gid,
            existingEntriesAtVolumes: existingEntries,
            recoverDirtyVolume: recoverDirtyVolume
        )

        let result = try await runElevated(
            shellScript: shellScript,
            volumeName: volume.volumeName,
            actionDescription: "mount \(volume.volumeName) read-write"
        )

        return CommandOutcome(
            commandSummary: "Mount Read-Write \(volume.deviceNode) (\(options.backend.shortName))",
            output: Self.combinedOutput(from: result)
        )
    }

    func mountReadOnly(volume: NTFSVolume) async throws -> CommandOutcome {
        guard MountCommandBuilder.isValidDeviceNode(volume.deviceNode) else {
            throw MountError.invalidDeviceIdentifier(volume.deviceNode)
        }

        var logSections: [String] = []

        if volume.mountState != .unmounted || volume.mountPoint != nil {
            let unmountResult = try await processRunner.run(
                executablePath: "/usr/sbin/diskutil",
                arguments: ["unmount", volume.deviceNode]
            )

            let unmountOutput = Self.combinedOutput(from: unmountResult)
            if !unmountOutput.isEmpty {
                logSections.append(unmountOutput)
            }

            if unmountResult.exitCode != 0 {
                let elevatedUnmountScript = try MountCommandBuilder.buildElevatedUnmountScript(
                    deviceNode: volume.deviceNode,
                    mountPoint: volume.mountPoint
                )
                let elevatedResult = try await runElevated(
                    shellScript: elevatedUnmountScript,
                    volumeName: volume.volumeName,
                    actionDescription: "unmount \(volume.volumeName)"
                )
                let elevatedOutput = Self.combinedOutput(from: elevatedResult)
                if !elevatedOutput.isEmpty {
                    logSections.append(elevatedOutput)
                }
            }
        }

        let mountResult = try await processRunner.run(
            executablePath: "/usr/sbin/diskutil",
            arguments: ["mount", volume.deviceNode]
        )

        if mountResult.exitCode != 0 {
            throw NTFS3GErrorClassifier.classify(
                exitCode: mountResult.exitCode,
                stderr: Self.combinedErrorText(from: mountResult),
                volumeName: volume.volumeName
            )
        }

        let mountOutput = Self.combinedOutput(from: mountResult)
        if !mountOutput.isEmpty {
            logSections.append(mountOutput)
        }

        return CommandOutcome(
            commandSummary: "Mount Read-Only \(volume.deviceNode)",
            output: logSections.joined(separator: "\n")
        )
    }

    func eject(volume: NTFSVolume) async throws -> CommandOutcome {
        guard MountCommandBuilder.isValidBSDName(volume.parentWholeDisk) else {
            throw MountError.invalidDeviceIdentifier(volume.parentWholeDisk)
        }

        let ejectResult = try await processRunner.run(
            executablePath: "/usr/sbin/diskutil",
            arguments: ["eject", volume.parentWholeDisk]
        )

        if ejectResult.exitCode == 0 {
            return CommandOutcome(
                commandSummary: "Eject \(volume.parentWholeDisk)",
                output: Self.combinedOutput(from: ejectResult)
            )
        }

        let elevatedEjectScript = try MountCommandBuilder.buildElevatedEjectScript(
            parentWholeDisk: volume.parentWholeDisk,
            mountPoint: volume.mountPoint
        )

        let elevatedResult = try await runElevated(
            shellScript: elevatedEjectScript,
            volumeName: volume.volumeName,
            actionDescription: "eject \(volume.volumeName)"
        )

        let parts = [
            Self.combinedOutput(from: ejectResult),
            Self.combinedOutput(from: elevatedResult)
        ].filter { !$0.isEmpty }

        return CommandOutcome(
            commandSummary: "Eject \(volume.parentWholeDisk) (elevated)",
            output: parts.joined(separator: "\n")
        )
    }

    private func runElevated(
        shellScript: String,
        volumeName: String,
        actionDescription: String
    ) async throws -> ProcessOutput {
        let password = await MainActor.run {
            AdminPasswordPrompter.prompt(forAction: actionDescription)
        }
        guard let password else {
            throw MountError.userCancelled
        }

        let stdinData = Data((password + "\n").utf8)
        let result = try await processRunner.run(
            executablePath: "/usr/bin/sudo",
            arguments: ["-S", "-k", "-p", "", "/bin/sh", "-c", shellScript],
            stdinData: stdinData
        )

        if result.exitCode != 0 {
            throw NTFS3GErrorClassifier.classify(
                exitCode: result.exitCode,
                stderr: Self.combinedErrorText(from: result),
                volumeName: volumeName
            )
        }

        return result
    }

    private static func combinedErrorText(from output: ProcessOutput) -> String {
        let stderr = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !stderr.isEmpty {
            return stderr
        }
        return output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func combinedOutput(from output: ProcessOutput) -> String {
        [
            output.stdout.trimmingCharacters(in: .whitespacesAndNewlines),
            output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
    }
}
