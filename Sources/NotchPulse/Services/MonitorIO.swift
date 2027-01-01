import Darwin
import Foundation

/// Drain stdout while the tool runs. Waiting for exit first blocks when the pipe fills.
/// A single monotonic deadline covers both stdout (including inherited descriptors) and exit.
enum MonitorProcess {
    static func run(
        _ executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        timeout: TimeInterval,
        currentDirectory: URL? = nil,
        consume: (Data) -> Bool
    ) -> Bool {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = currentDirectory
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do {
            try process.run()
        } catch {
            return false
        }
        defer {
            if process.isRunning {
                process.terminate()
                if exited.wait(timeout: .now() + 0.4) == .timedOut, process.isRunning, process.processIdentifier > 0 {
                    _ = Darwin.kill(process.processIdentifier, SIGKILL)
                    _ = exited.wait(timeout: .now() + 0.4)
                }
            }
            try? pipe.fileHandleForReading.close()
        }

        let deadline = DispatchTime.now() + timeout
        var fd = pollfd(fd: pipe.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        var bytes = [UInt8](repeating: 0, count: 64 * 1024)
        while !Task.isCancelled && DispatchTime.now() < deadline {
            let ready = poll(&fd, 1, 100)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { return false }
            let count = bytes.withUnsafeMutableBytes { Darwin.read(fd.fd, $0.baseAddress, $0.count) }
            if count == 0 {
                return exited.wait(timeout: deadline) == .success && process.terminationStatus == 0
            }
            if count < 0 && errno == EINTR { continue }
            guard count > 0, consume(Data(bytes.prefix(count))) else { return false }
        }
        return false
    }

    static func output(
        _ executable: String,
        arguments: [String],
        environment: [String: String]? = nil,
        timeout: TimeInterval,
        limit: Int = 1024 * 1024
    ) -> Data? {
        var result = Data()
        let ok = run(executable, arguments: arguments, environment: environment, timeout: timeout) { chunk in
            guard chunk.count <= limit - result.count else { return false }
            result.append(chunk)
            return true
        }
        return ok ? result : nil
    }
}

/// Keep startup metadata and recent events without materializing every line of a long session.
/// Trim partial records at both sides of a skipped gap. JSON decoding is per record, so a
/// half-written UTF-8 character at EOF cannot hide the rest of the session.
struct TranscriptWindow {
    private static let headerBytes = 512 * 1024
    private static let tailBytes = 2 * 1024 * 1024

    let header: [Data]
    let recent: [Data]

    init?(file: URL, zstd: String? = nil) {
        var head = Data()
        var tail = Data()
        var skipped = false
        if let zstd {
            let ok = MonitorProcess.run(zstd, arguments: ["-dc", "--quiet", file.path], timeout: 5) { chunk in
                let offset = min(Self.headerBytes - head.count, chunk.count)
                head.append(chunk.prefix(offset))
                tail.append(chunk.dropFirst(offset))
                if tail.count > Self.tailBytes * 2 {
                    skipped = true
                    tail = Data(tail.suffix(Self.tailBytes))
                }
                return true
            }
            guard ok else { return nil }
            if tail.count > Self.tailBytes {
                skipped = true
                tail = Data(tail.suffix(Self.tailBytes))
            }
        } else {
            do {
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                let size = try handle.seekToEnd()
                try handle.seek(toOffset: 0)
                head = try handle.read(upToCount: Self.headerBytes) ?? Data()
                if size > UInt64(Self.headerBytes + Self.tailBytes) {
                    skipped = true
                    try handle.seek(toOffset: size - UInt64(Self.tailBytes))
                }
                tail = try handle.read(upToCount: Self.tailBytes) ?? Data()
            } catch {
                return nil
            }
        }

        if skipped {
            header = Array(head.prefix(upTo: head.lastIndex(of: 10) ?? head.startIndex).split(separator: 10).prefix(24))
            recent = Array(tail.drop(while: { $0 != 10 }).split(separator: 10).suffix(180))
        } else {
            head.append(tail)
            let lines = head.split(separator: 10)
            header = Array(lines.prefix(24))
            recent = Array(lines.suffix(180))
        }
    }
}
