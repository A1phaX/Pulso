import Foundation

public struct PulsoError: LocalizedError, CustomStringConvertible {
    public let message: String
    public init(_ m: String) { message = m }
    public var errorDescription: String? { message }
    public var description: String { message }
}

public enum Tool: String, Sendable {
    case ffmpeg, ffprobe, node, deno, ytdlp = "yt-dlp", eyes = "pulso-eyes", voices = "pulso-voices"
    public var path: String? {
        // Apps launched from Finder do not inherit the shell PATH.
        let own = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().path ?? ""
        let dirs = [own, Paths.tools.path, "/opt/homebrew/bin", "/usr/local/bin"] + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return dirs.map { "\($0)/\(rawValue)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    func require() throws -> String {
        guard let p = path else { throw PulsoError("\(rawValue) is not installed. \(self == .eyes || self == .voices ? "Build it with: scripts/helpers.sh" : self == .ytdlp ? "Run: pulso setup" : "Install it with: brew install ffmpeg")") }
        return p
    }
}

public struct RunResult: Sendable { public let out: Data; public let err: String }

/// Collects a pipe on its own queue so that neither stream can fill up and stall the child.
private final class Drain: @unchecked Sendable {
    private let lock = NSLock(), done = DispatchSemaphore(value: 0)
    private var data = Data()
    private let keep: Int?
    init(_ h: FileHandle, keepLast: Int? = nil, onLine: (@Sendable (String) -> Void)? = nil) {
        keep = keepLast
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var pending = Data()
            while true {
                let d = h.availableData
                if d.isEmpty { break }
                lock.withLock { data.append(d); if let k = keep, data.count > k * 2 { data = Data(data.suffix(k)) } }
                if let onLine {
                    pending.append(d)
                    while let nl = pending.firstIndex(of: 10) {
                        onLine(String(decoding: pending[pending.startIndex..<nl], as: UTF8.self))
                        pending = Data(pending[pending.index(after: nl)...])
                    }
                }
            }
            done.signal()
        }
    }
    func wait() -> Data { done.wait(); return lock.withLock { data } }
}

/// FFmpeg exits normally when asked to stop, so cancellation has to be remembered separately.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock(); private var on = false
    func set() { lock.withLock { on = true } }
    var isSet: Bool { lock.withLock { on } }
}

/// Does long blocking work off to the side. A detached task does not hear that its caller was stopped, so the stop is passed on.
/// The caller is let go at once: macOS can take most of a minute to prepare its text reader after an update, and nothing can interrupt that.
/// What is left of the work ends at its next check, and its result is dropped.
public func aside<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    let once = Once<T>()
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { c in
            once.wait(c)
            once.hold(Task.detached(priority: .userInitiated) { once.end(Result { try work() }) })
        }
    } onCancel: { once.stop() }
}

/// Answers a waiting caller exactly once, whichever comes first: the result or the stop.
private final class Once<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: CheckedContinuation<T, Error>?, early: Result<T, Error>?, task: Task<Void, Never>?, stopped = false
    func wait(_ c: CheckedContinuation<T, Error>) {
        let r = lock.withLock { () -> Result<T, Error>? in if early == nil { waiting = c }; return early }
        if let r { c.resume(with: r) }
    }
    func hold(_ t: Task<Void, Never>) { if lock.withLock({ task = t; return stopped }) { t.cancel() } }
    func end(_ r: Result<T, Error>) {
        let c = lock.withLock { () -> CheckedContinuation<T, Error>? in if early == nil { early = r }; defer { waiting = nil }; return waiting }
        c?.resume(with: r)
    }
    func stop() { let t = lock.withLock { stopped = true; return task }; t?.cancel(); end(.failure(CancellationError())) }
}

/// Runs a tool to completion. Cancelling the task terminates the child process.
@discardableResult
public func run(_ tool: Tool, _ args: [String], onOutputLine: (@Sendable (String) -> Void)? = nil) async throws -> RunResult {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: try tool.require())
    p.arguments = args
    p.standardInput = FileHandle.nullDevice
    let o = Pipe(), e = Pipe(), stopped = Flag()
    p.standardOutput = o; p.standardError = e
    try Task.checkCancellation()
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<RunResult, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do { try p.run() } catch { return c.resume(throwing: error) }
                if stopped.isSet { p.terminate() } // cancelled while launching
                let od = Drain(o.fileHandleForReading, onLine: onOutputLine)
                let ed = Drain(e.fileHandleForReading, keepLast: onOutputLine == nil ? nil : 65536)
                p.waitUntilExit()
                let out = od.wait(), err = String(decoding: ed.wait(), as: UTF8.self)
                if stopped.isSet || p.terminationReason == .uncaughtSignal && [SIGINT, SIGTERM].contains(p.terminationStatus) { c.resume(throwing: CancellationError()) }
                else if p.terminationReason == .uncaughtSignal { c.resume(throwing: PulsoError("\(tool.rawValue) stopped unexpectedly (signal \(p.terminationStatus)).")) } // a crash is not the person pressing stop
                else if p.terminationStatus != 0 {
                    c.resume(throwing: PulsoError("\(tool.rawValue) failed: \(err.split(separator: "\n").suffix(3).joined(separator: " | "))"))
                } else { c.resume(returning: RunResult(out: out, err: err)) }
            }
        }
    } onCancel: { stopped.set(); if p.isRunning { p.terminate() } }
}

/// ffmpeg with real progress, parsed from its own `out_time_us` reports.
public func ffmpeg(_ args: [String], duration: Double = 0, progress: (@Sendable (Double) -> Void)? = nil) async throws {
    try await run(.ffmpeg, ["-hide_banner", "-nostdin", "-y", "-loglevel", "error", "-progress", "pipe:1", "-nostats"] + args) { line in
        guard let progress, duration > 0, line.hasPrefix("out_time_us="), let us = Double(line.dropFirst(12)) else { return }
        progress(min(1, max(0, us / 1e6 / duration)))
    }
}
