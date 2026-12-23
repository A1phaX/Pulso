import Foundation

/// Clips while a stream is still on. The stream is recorded to a file that keeps growing, and PULSO works through it one part at a time.
public struct Live: Sendable {
    /// Seconds in a part, and how much of the previous part each one starts with, so a moment on the border is whole in one of them.
    public var part = 600.0, overlap = 60.0
    /// Recording ends by itself after this long. A stream can run for days.
    public var limit = 12 * 3600.0
    public init() {}

    /// The next stretch to work on, or nil while there is not enough yet.
    func next(done: Double, recorded: Double, ended: Bool) -> ClosedRange<Double>? {
        let from = max(0, done - overlap)
        if recorded >= done + part + 3 { return from...(done + part) }
        return ended && recorded - done >= 30 ? from...recorded : nil
    }
    /// Whether a clip was already made in the part before. `made` and `c` are in stream time.
    static func repeats(_ c: ClosedRange<Double>, _ made: [ClosedRange<Double>]) -> Bool {
        made.contains { m in min(m.upperBound, c.upperBound) - max(m.lowerBound, c.lowerBound) > 0.4 * min(m.upperBound - m.lowerBound, c.upperBound - c.lowerBound) }
    }

    public struct State: Sendable {
        public var recorded = 0.0, done = 0.0, working: ClosedRange<Double>?, step = "", ended = false, lost = false, clips: [ExportedClip] = [], trouble: String?
        public init() {}
    }

    /// The recordings of one stream. Streams drop out, and then PULSO connects again and goes on in a new file.
    public final class Tape: @unchecked Sendable {
        private let lock = NSLock(), again: (@Sendable () async throws -> Recording?)?
        private var files: [Recording], stopped = false, over = false
        /// `again` starts a new recording, or gives nil when the stream has really ended.
        public init(_ first: Recording, again: (@Sendable () async throws -> Recording?)? = nil) { files = [first]; self.again = again }
        /// A file played as a stream, to check live clipping without one. If the player is stopped from outside, it is picked up again like a stream that dropped out.
        public static func replay(_ f: URL, speed: Double, to folder: URL) async throws -> Tape {
            let long = try await probe(f).duration, began = Date()
            return Tape(try .replay(f, speed: speed, to: folder)) { let at = Date().timeIntervalSince(began) * speed; return at < long - 5 ? try .replay(f, speed: speed, from: at, to: folder) : nil }
        }
        var all: [Recording] { lock.withLock { files } }
        /// Nothing more is coming.
        var ended: Bool { lock.withLock { over || (stopped || again == nil) && files.last!.ended } }
        /// The connection is gone, and PULSO is trying to get it back.
        var lost: Bool { lock.withLock { !over && !stopped && again != nil && files.last!.ended } }
        public func stop() { let f = lock.withLock { stopped = true; return files.last! }; f.stop() }
        public var said: String { all.last!.said }
        /// Seconds to wait before each attempt. A stream that came back starts the count anew.
        static let waits: [Double] = [8, 30, 60, 120, 300]
        func watch() async {
            guard let again else { return }
            var tries = 0
            while !Task.isCancelled, !lock.withLock({ stopped }) {
                let last = all.last!
                if !last.ended { if tries > 0, await last.length() > 60 { tries = 0 }; try? await Task.sleep(for: .seconds(3)); continue }
                log("live: the recording stopped after \(Int(await last.length())) s: \(last.reason)")
                guard tries < Self.waits.count else { break }
                try? await Task.sleep(for: .seconds(Self.waits[tries])); tries += 1
                if Task.isCancelled || lock.withLock({ stopped }) { break }
                do { guard let r = try await again() else { log("live: the stream has ended"); break }; let late = lock.withLock { if !stopped { files.append(r) }; return stopped }; if late { r.stop() } else { log("live: connected again") } }
                catch { log("live: \(error.localizedDescription)"); if RemoteSource.isLimit(error.localizedDescription) { break } }
            }
            lock.withLock { over = true }
        }
    }

    /// Works until the stream ends or `tape` is stopped, then finishes what was recorded. Cancelling the task stops at once.
    public func run(_ tape: Tape, title: String, origin: RemoteVideo?, store: Store, preferences: HighlightPreferences, settings: ExportSettings, locale: String, to folder: URL,
                    turn: @escaping @Sendable () async throws -> @Sendable () -> Void = { {} }, tell: @escaping @Sendable (State) -> Void) async throws -> State {
        let board = Board(tell); var made: [ClosedRange<Double>] = [], n = 0, k = 0, base = 0.0, done = 0.0
        let home = tape.all[0].file.deletingLastPathComponent(), limit = limit
        // Counting and connecting again go on while a part is being worked on.
        let watch = Task { await tape.watch() }
        let clock = Task { while !Task.isCancelled {
            var sum = 0.0; for f in tape.all { sum += await f.length() }; let e = tape.ended, l = tape.lost; board.set { $0.recorded = max($0.recorded, sum); $0.ended = e; $0.lost = l }
            if !e, sum > limit { tape.stop() }
            if !e, !Self.hasRoom(home) { tape.stop(); board.set { $0.trouble = "Less than 5 GB is free, so the recording stopped. What was recorded is still being clipped." } }
            try await Task.sleep(for: .seconds(5))
        } }
        defer { tape.stop(); watch.cancel(); clock.cancel() }
        while true {
            try Task.checkCancellation()
            // Asked in this order, so that nothing recorded in between is missed.
            let over = tape.ended, files = tape.all, f = files[k], closed = f.ended, have = await f.length()
            guard let r = next(done: done, recorded: have, ended: closed) else {
                if closed, k + 1 < files.count { if done > 0 { try? FileManager.default.removeItem(at: f.file) }; k += 1; base += have; done = 0; continue }
                if closed, over { if done > 0 { try? FileManager.default.removeItem(at: f.file) }; break } // the parts hold everything. The long file was only PULSO's own working copy
                try await Task.sleep(for: .seconds(3)); continue
            }
            n += 1; let at = base + r.lowerBound; board.set { $0.working = at...(base + r.upperBound); $0.step = "Waiting for its turn" }
            let file = home.appending(path: tape.all[0].file.deletingPathExtension().lastPathComponent + String(format: "-part%02d.mp4", n))
            do {
                let leave = try await turn(); defer { leave() }
                try await f.cut(r, to: file)
                let pipe = Pipeline(store: store, onProgress: { p in board.set { $0.step = p.stage.rawValue } })
                let a = try await pipe.analyze(file, locale: locale, preferences: preferences, title: "\(title), part \(n)", origin: origin)
                var s = settings; s.suit(a.outcome.focus, a.outcome.genre?.kind)
                let fresh = a.outcome.candidates.filter { !Self.repeats((at + $0.start)...(at + $0.end), made) }
                made += fresh.map { (at + $0.start)...(at + $0.end) }
                if !fresh.isEmpty { let ready = try await pipe.export(a, clips: fresh, settings: s, to: folder.appending(path: String(format: "Part %02d", n))); board.set { $0.clips += ready } }
            } catch is CancellationError { throw CancellationError() } catch {
                // One quiet or broken part must not end the rest.
                let m = "Part \(n) gave no clips: \(error.localizedDescription)"; log("live: part \(n) \(error)"); board.set { $0.trouble = m }
            }
            done = r.upperBound; board.set { $0.done = base + r.upperBound; $0.working = nil; $0.step = "" }
        }
        if n == 0, board.state.recorded >= 1 { board.set { $0.trouble = "Only \(Int($0.recorded)) seconds were recorded, too little for a clip. The recording is in \(home.path)." } }
        board.set { $0.ended = true }
        return board.state
    }
    static func hasRoom(_ u: URL) -> Bool { Double((try? u.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max) > 5e9 }

    private final class Board: @unchecked Sendable {
        private let lock = NSLock(), tell: @Sendable (State) -> Void; private var s = State()
        init(_ t: @escaping @Sendable (State) -> Void) { tell = t }
        var state: State { lock.withLock { s } }
        func set(_ f: (inout State) -> Void) { let v = lock.withLock { f(&s); return s }; tell(v) }
    }

    /// A tool writing one growing MPEG-TS file, which can be read before it is finished.
    public final class Recording: @unchecked Sendable {
        public let file: URL
        private let p = Process(), words = Pipe(), lock = NSLock(); private var last = ""
        init(_ tool: String, _ arguments: [String], file: URL) throws {
            self.file = file; try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments; p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = words
            words.fileHandleForReading.readabilityHandler = { [weak self] h in let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; return }; guard let self else { return }; self.lock.withLock { self.last = String((self.last + String(decoding: d, as: UTF8.self)).suffix(3000)) } }
            try p.run()
        }
        /// Plays a file at the pace of a stream, from `at` seconds on.
        static func replay(_ f: URL, speed: Double, from at: Double = 0, to folder: URL) throws -> Recording {
            let out = folder.appending(path: "replay-\(Int(Date().timeIntervalSince1970)).ts")
            return try Recording(try Tool.ffmpeg.require(), ["-hide_banner", "-nostdin", "-loglevel", "error", "-readrate", "\(speed)", "-ss", String(format: "%.2f", at), "-i", f.path, "-map", "0:V:0", "-map", "0:a:0", "-c", "copy", "-f", "mpegts", out.path], file: out)
        }
        deinit { stop() }
        public var ended: Bool { !p.isRunning }
        /// The last line that says something went wrong, without web addresses.
        var reason: String { let l = said.split(whereSeparator: \.isNewline); return String((l.last { $0.localizedCaseInsensitiveContains("error") || $0.contains("HTTP") } ?? l.last ?? "no reason given").prefix(300)).replacingOccurrences(of: #"https?://\S+"#, with: "(address)", options: .regularExpression) }
        /// What the tool said last, for when nothing was recorded.
        public var said: String { lock.withLock { last } }
        /// Interrupting lets the tool close the file properly.
        public func stop() { if p.isRunning { p.interrupt() } }
        /// Seconds recorded so far, from the time stamps at both ends of the file.
        func length() async -> Double {
            guard FileManager.default.fileExists(atPath: file.path), let r = try? await PulsoKit.run(.ffprobe, ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", file.path]) else { return 0 }
            return Double(String(decoding: r.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        }
        func cut(_ r: ClosedRange<Double>, to out: URL) async throws {
            try await PulsoKit.run(.ffmpeg, ["-hide_banner", "-nostdin", "-loglevel", "error", "-y", "-ss", String(format: "%.2f", r.lowerBound), "-i", file.path, "-t", String(format: "%.2f", r.upperBound - r.lowerBound), "-map", "0:V:0", "-map", "0:a:0", "-c", "copy", "-bsf:a", "aac_adtstoasc", "-avoid_negative_ts", "make_zero", "-movflags", "+faststart", out.path])
        }
    }
}

extension RemoteSource {
    /// Starts recording a public stream from now on.
    public static func record(_ v: RemoteVideo, maxHeight: Int = 1080, to folder: URL) throws -> Live.Recording {
        try mayAsk(v.link)
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; let name = "\(v.site)-\(v.id)-live-\(f.string(from: Date()))".map { $0.isLetter || $0.isNumber || "-_".contains($0) ? String($0) : "_" }.joined()
        let file = folder.appending(path: name + ".ts")
        return try Live.Recording(try Tool.ytdlp.require(), common + ["-f", "b[height<=\(maxHeight)][protocol^=m3u8]/bv*[height<=\(maxHeight)][protocol^=m3u8]+ba[protocol^=m3u8]/b[height<=\(maxHeight)]/b", "--hls-use-mpegts", "--no-part", "--no-live-from-start", "--retries", "10", "--fragment-retries", "10", "-o", file.path, "--", v.link], file: file)
    }
    /// Why a recording is empty, in plain words.
    /// Records a stream and connects again when it drops out.
    public static func tape(_ v: RemoteVideo, to folder: URL) throws -> Live.Tape {
        try Live.Tape(try record(v, to: folder)) { let now = try await look(v.link, live: true); return now.live == true ? try record(now, to: folder) : nil }
    }
    public static func whyEmpty(_ r: Live.Tape, _ link: String) -> PulsoError { explain(PulsoError(r.said.split(separator: "\n").last { $0.contains("ERROR") }.map(String.init) ?? "Nothing could be recorded from this stream."), link) }
}
