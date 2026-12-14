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

        if options.backend == .macFUSEFSKit, let helperPath = Self.locateFDMountHelper() {
            return try await mountReadWriteWithFDMountHelper(
                helperPath: helperPath,
                volume: volume,
                ntfs3gPath: ntfs3gPath,
                options: options,
                uid: uid,
                gid: gid,
                existingEntriesAtVolumes: existingEntries,
                recoverDirtyVolume: recoverDirtyVolume
            )
        }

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

    private func mountReadWriteWithFDMountHelper(
        helperPath: String,
        volume: NTFSVolume,
        ntfs3gPath: String,
        options: MountOptions,
        uid: UInt32,
        gid: UInt32,
        existingEntriesAtVolumes: Set<String>,
        recoverDirtyVolume: Bool
    ) async throws -> CommandOutcome {
        let targetMountPoint = MountCommandBuilder.resolveTargetMountPoint(
            for: volume,
            existingEntriesAtVolumes: existingEntriesAtVolumes
        )
        let ntfsfixPath = Self.locateNTFSFix(near: ntfs3gPath)

        let helperArgs = try MountCommandBuilder.buildFDMountArguments(
            volume: volume,
            ntfs3gPath: ntfs3gPath,
            targetMountPoint: targetMountPoint,
            options: options,
            uid: uid,
            gid: gid,
            recoverDirtyVolume: recoverDirtyVolume,
            ntfsfixPath: ntfsfixPath
        )

        let result = try await runElevatedExecutable(
            executablePath: helperPath,
            arguments: helperArgs,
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
            var unmounted = false

            // For user-owned FSKit mounts, unmounting by mount point works without root.
            if let mountPoint = volume.mountPoint, !mountPoint.isEmpty {
                let directUmount = try await processRunner.run(
                    executablePath: "/sbin/umount",
                    arguments: [mountPoint]
                )
                let directOut = Self.combinedOutput(from: directUmount)
                if !directOut.isEmpty { logSections.append(directOut) }
                if directUmount.exitCode == 0 {
                    unmounted = true
                }
            }

            if !unmounted {
                let unmountResult = try await processRunner.run(
                    executablePath: "/usr/sbin/diskutil",
                    arguments: ["unmount", volume.deviceNode]
                )
                let unmountOutput = Self.combinedOutput(from: unmountResult)
                if !unmountOutput.isEmpty {
                    logSections.append(unmountOutput)
                }
                if unmountResult.exitCode == 0 {
                    unmounted = true
                }
            }

            if !unmounted {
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

        // Collect all mount points associated with this volume: the active FSKit mount point,
        // the canonical /Volumes/<volumeName> path (in case a duplicate RO mount shadowed it),
        // and the raw physical device node.
        var mountPointsToUnmount: [String] = []
        if let mountPoint = volume.mountPoint, !mountPoint.isEmpty {
            mountPointsToUnmount.append(mountPoint)
        }
        let canonicalPath = "/Volumes/\(volume.volumeName)"
        if !mountPointsToUnmount.contains(canonicalPath) {
            mountPointsToUnmount.append(canonicalPath)
        }

        var unmountedAny = false
        for mp in mountPointsToUnmount {
            let du = try? await processRunner.run(
                executablePath: "/usr/sbin/diskutil",
                arguments: ["unmount", mp]
            )
            if du?.exitCode == 0 {
                unmountedAny = true
                continue
            }
            let um = try? await processRunner.run(
                executablePath: "/sbin/umount",
                arguments: [mp]
            )
            if um?.exitCode == 0 {
                unmountedAny = true
            }
        }

        // Also unmount any duplicate read-only mount directly on the physical device node.
        let devUnmount = try? await processRunner.run(
            executablePath: "/usr/sbin/diskutil",
            arguments: ["unmount", volume.deviceNode]
        )
        if devUnmount?.exitCode == 0 {
            unmountedAny = true
        }

        // Allow ntfs-3g-fskit time to flush dirty NTFS buffers and close /dev/fd/3 before ejecting.
        if unmountedAny {
            try? await Task.sleep(for: .milliseconds(450))
        }

        var ejectResult = try await processRunner.run(
            executablePath: "/usr/sbin/diskutil",
            arguments: ["eject", volume.parentWholeDisk]
        )
        for _ in 0..<3 where ejectResult.exitCode != 0 {
            try? await Task.sleep(for: .milliseconds(500))
            ejectResult = try await processRunner.run(
                executablePath: "/usr/sbin/diskutil",
                arguments: ["eject", volume.parentWholeDisk]
            )
        }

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
        try await runElevatedExecutable(
            executablePath: "/bin/sh",
            arguments: ["-c", shellScript],
            volumeName: volumeName,
            actionDescription: actionDescription
        )
    }

    private func runElevatedExecutable(
        executablePath: String,
        arguments: [String],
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
            arguments: ["-S", "-k", "-p", "", executablePath] + arguments,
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

    private static func locateFDMountHelper() -> String? {
        guard let execURL = Bundle.main.executableURL else { return nil }
        let helperPath = execURL
            .deletingLastPathComponent()
            .appendingPathComponent("ntfs-magic-fdmount")
            .path
        return FileManager.default.isExecutableFile(atPath: helperPath) ? helperPath : nil
    }

    private static func locateNTFSFix(near ntfs3gPath: String) -> String? {
        let candidates = [
            MountCommandBuilder.siblingNTFSFixPath(forNTFS3GPath: ntfs3gPath),
            "/opt/homebrew/bin/ntfsfix",
            "/usr/local/bin/ntfsfix"
        ]
        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }
        return nil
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
