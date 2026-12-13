import Darwin
import Foundation
import os

struct ProcessOutput: Sendable, Equatable {
    let exitCode: Int32
    let stdoutData: Data
    let stderrData: Data

    var stdout: String {
        String(decoding: stdoutData, as: UTF8.self)
    }

    var stderr: String {
        String(decoding: stderrData, as: UTF8.self)
    }
}

struct ProcessRunner: Sendable {
    init() {}

    func run(
        executablePath: String,
        arguments: [String] = [],
        stdinData: Data? = nil
    ) async throws -> ProcessOutput {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let output = try Self.runSynchronously(
                        executablePath: executablePath,
                        arguments: arguments,
                        stdinData: stdinData
                    )
                    continuation.resume(returning: output)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func runSynchronously(
        executablePath: String,
        arguments: [String],
        stdinData: Data?
    ) throws -> ProcessOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdinPipe: Pipe?
        if stdinData != nil {
            let pipe = Pipe()
            process.standardInput = pipe
            stdinPipe = pipe
        } else {
            process.standardInput = FileHandle.nullDevice
            stdinPipe = nil
        }

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()

        if let stdinPipe, let stdinData {
            try? stdinPipe.fileHandleForReading.close()
            try? stdinPipe.fileHandleForWriting.write(contentsOf: stdinData)
            try? stdinPipe.fileHandleForWriting.close()
        }

        // Ensure the parent's copies of the write ends are closed so reading sees EOF cleanly.
        try? stdoutPipe.fileHandleForWriting.close()
        try? stderrPipe.fileHandleForWriting.close()

        let stdoutFD = stdoutPipe.fileHandleForReading.fileDescriptor
        let stderrFD = stderrPipe.fileHandleForReading.fileDescriptor

        let stdoutStorage = OSAllocatedUnfairLock(initialState: Data())
        let stderrStorage = OSAllocatedUnfairLock(initialState: Data())

        let readGroup = DispatchGroup()
        let readQueue = DispatchQueue.global(qos: .userInitiated)

        readGroup.enter()
        readQueue.async {
            let data = readAll(fromFileDescriptor: stdoutFD)
            stdoutStorage.withLock { $0 = data }
            readGroup.leave()
        }

        readGroup.enter()
        readQueue.async {
            let data = readAll(fromFileDescriptor: stderrFD)
            stderrStorage.withLock { $0 = data }
            readGroup.leave()
        }

        withExtendedLifetime((stdoutPipe, stderrPipe)) {
            readGroup.wait()
        }

        process.waitUntilExit()

        try? stdoutPipe.fileHandleForReading.close()
        try? stderrPipe.fileHandleForReading.close()

        let stdoutData = stdoutStorage.withLock { $0 }
        let stderrData = stderrStorage.withLock { $0 }

        return ProcessOutput(
            exitCode: process.terminationStatus,
            stdoutData: stdoutData,
            stderrData: stderrData
        )
    }

    private static func readAll(fromFileDescriptor fd: Int32) -> Data {
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)

        while true {
            let bytesRead = Darwin.read(fd, &buffer, buffer.count)
            if bytesRead > 0 {
                result.append(buffer, count: bytesRead)
            } else if bytesRead == 0 {
                break
            } else {
                if errno == EINTR {
                    continue
                }
                break
            }
        }

        return result
    }
}
