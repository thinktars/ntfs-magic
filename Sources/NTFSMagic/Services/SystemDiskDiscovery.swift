import Darwin
import Foundation
import NTFSMagicCore

struct SystemDiskDiscovery: DiskDiscovering, Sendable {
    private let processRunner: ProcessRunner

    init(processRunner: ProcessRunner = ProcessRunner()) {
        self.processRunner = processRunner
    }

    func discoverVolumes() async throws -> [NTFSVolume] {
        let activeMounts = Self.readActiveMounts()

        let listOutput = try await processRunner.run(
            executablePath: "/usr/sbin/diskutil",
            arguments: ["list", "-plist"]
        )

        guard listOutput.exitCode == 0 else {
            let detail = listOutput.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw MountError.commandFailed(
                exitCode: listOutput.exitCode,
                detail: detail.isEmpty ? "Failed to run diskutil list -plist." : detail
            )
        }

        let candidates = try DiskutilPlistParser.parseCandidatePartitions(
            fromListPlist: listOutput.stdoutData
        )
        guard !candidates.isEmpty else {
            return []
        }

        let runner = processRunner
        var discovered: [NTFSVolume] = []
        var seenBSDNames: Set<String> = []

        await withTaskGroup(of: NTFSVolume?.self) { group in
            for candidate in candidates {
                let bsdName = candidate.bsdName
                group.addTask {
                    guard let infoOutput = try? await runner.run(
                        executablePath: "/usr/sbin/diskutil",
                        arguments: ["info", "-plist", bsdName]
                    ),
                    infoOutput.exitCode == 0 else {
                        return nil
                    }

                    return try? DiskutilPlistParser.parseNTFSVolume(
                        fromInfoPlist: infoOutput.stdoutData,
                        activeMounts: activeMounts
                    )
                }
            }

            for await volume in group {
                if let volume, seenBSDNames.insert(volume.bsdName).inserted {
                    discovered.append(volume)
                }
            }
        }

        discovered.sort { lhs, rhs in
            let nameOrder = lhs.volumeName.localizedCaseInsensitiveCompare(rhs.volumeName)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.bsdName.localizedStandardCompare(rhs.bsdName) == .orderedAscending
        }

        return discovered
    }

    static func readActiveMounts() -> [ActiveMountEntry] {
        let count = Darwin.getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else {
            return []
        }

        let capacity = Int(count) + 8
        var entries = Array<Darwin.statfs>(repeating: Darwin.statfs(), count: capacity)
        let bufferSize = Int32(capacity * MemoryLayout<Darwin.statfs>.stride)

        let actualCount = entries.withUnsafeMutableBufferPointer { buffer in
            Darwin.getfsstat(buffer.baseAddress, bufferSize, MNT_NOWAIT)
        }

        guard actualCount > 0 else {
            return []
        }

        let validCount = min(Int(actualCount), entries.count)
        var mounts: [ActiveMountEntry] = []
        mounts.reserveCapacity(validCount)

        for index in 0..<validCount {
            let fs = entries[index]
            let deviceFrom = cString(from: fs.f_mntfromname)
            let mountPoint = cString(from: fs.f_mntonname)
            let filesystemType = cString(from: fs.f_fstypename)
            let isReadOnly = (fs.f_flags & UInt32(MNT_RDONLY)) != 0

            mounts.append(
                ActiveMountEntry(
                    deviceFrom: deviceFrom,
                    mountPoint: mountPoint,
                    filesystemType: filesystemType,
                    isReadOnly: isReadOnly
                )
            )
        }

        return mounts
    }

    private static func cString<T>(from tuple: T) -> String {
        withUnsafeBytes(of: tuple) { rawBuffer in
            let bytes = rawBuffer.bindMemory(to: UInt8.self)
            let length = bytes.firstIndex(of: 0) ?? bytes.count
            return String(decoding: bytes.prefix(length), as: UTF8.self)
        }
    }
}
