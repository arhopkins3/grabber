import Foundation
import Synchronization

public struct ProcessOutput: Sendable {
    public var status: Int32
    public var stdout: Data
    public var stderr: String
}

public enum ProcessRunner {
    private static let running = Mutex<[ObjectIdentifier: State]>([:])

    /// For quitting: tools run in their own process groups and would otherwise outlive the app.
    public static func stopAll() {
        for state in running.withLock({ Array($0.values) }) { state.cancel() }
    }

    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private let process: Process
        private var cancelled = false
        var out = Data(), err = Data()

        init(_ process: Process) { self.process = process }

        func start() throws {
            lock.lock(); defer { lock.unlock() }
            if cancelled { throw CancellationError() }
            try process.run()
        }

        /// Stops the tool and any helper it started (yt-dlp runs ffmpeg and deno).
        func cancel() {
            lock.lock(); defer { lock.unlock() }
            cancelled = true
            guard process.isRunning else { return }
            let pid = process.processIdentifier
            if getpgid(pid) == pid { kill(-pid, SIGTERM) } else { process.terminate() }
        }
    }

    public static func run(_ tool: URL, _ arguments: [String], directory: URL? = nil,
                           onLine: (@Sendable (String) -> Void)? = nil) async throws -> ProcessOutput {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        process.currentDirectoryURL = directory
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = (Tools.searchPaths + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
        environment["PYTHONUNBUFFERED"] = "1"
        environment["NO_COLOR"] = "1"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let outPipe = Pipe(), errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        let state = State(process)
        running.withLock { $0[ObjectIdentifier(state)] = state }
        defer { _ = running.withLock { $0.removeValue(forKey: ObjectIdentifier(state)) } }

        let output: ProcessOutput = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let group = DispatchGroup()
                group.enter()
                process.terminationHandler = { _ in group.leave() }
                do { try state.start() } catch {
                    process.terminationHandler = nil
                    group.leave()
                    continuation.resume(throwing: error)
                    return
                }
                let outHandle = outPipe.fileHandleForReading, errHandle = errPipe.fileHandleForReading
                DispatchQueue.global().async(group: group) {
                    var pending = Data()
                    while case let chunk = outHandle.availableData, !chunk.isEmpty {
                        state.out.append(chunk)
                        guard let onLine else { continue }
                        pending.append(chunk)
                        while let newline = pending.firstIndex(of: 0x0A) {
                            onLine(String(decoding: pending[pending.startIndex..<newline], as: UTF8.self))
                            pending = Data(pending[(newline + 1)...])
                        }
                    }
                }
                DispatchQueue.global().async(group: group) {
                    while case let chunk = errHandle.availableData, !chunk.isEmpty { state.err.append(chunk) }
                }
                group.notify(queue: .global()) {
                    continuation.resume(returning: .init(status: process.terminationStatus, stdout: state.out,
                                                         stderr: String(decoding: state.err, as: UTF8.self)))
                }
            }
        } onCancel: { state.cancel() }
        try Task.checkCancellation()
        return output
    }
}

public enum Tools {
    public static let searchPaths = ["/opt/homebrew/bin", "/usr/local/bin"]

    public static func find(_ name: String) -> URL? {
        searchPaths.map { URL(filePath: $0).appending(path: name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    public static func require(_ name: String) throws -> URL {
        guard let url = find(name) else { throw GrabError.missingTool(name) }
        return url
    }

    public static var missing: [String] { ["yt-dlp", "ffmpeg", "ffprobe", "deno"].filter { find($0) == nil } }

    public static func ytDlpVersion() async -> String? {
        guard let tool = find("yt-dlp"), let out = try? await ProcessRunner.run(tool, ["--version"]), out.status == 0 else { return nil }
        return String(decoding: out.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// yt-dlp versions are release dates ("2026.12.12").
    public static func ageInDays(ofVersion version: String, now: Date = .now) -> Int? {
        let n = version.split(separator: ".").compactMap { Int($0) }
        guard n.count >= 3, let date = Calendar(identifier: .gregorian).date(from: .init(year: n[0], month: n[1], day: n[2])) else { return nil }
        return Int(now.timeIntervalSince(date) / 86400)
    }

    public static func updateYtDlp() async throws {
        let out = try await ProcessRunner.run(require("brew"), ["upgrade", "yt-dlp"])
        if out.status != 0 { throw GrabError.other(String(out.stderr.suffix(400))) }
    }
}
