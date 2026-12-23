import Foundation

/// The strongest seconds of several clips in one video.
public struct Montage: Codable, Hashable, Sendable {
    public enum Order: String, Codable, CaseIterable, Sendable { case time = "As it happened", countdown = "Countdown to the best" }
    public var title = ""
    /// Seconds for each moment.
    public var each = 9.0
    public var order = Order.time
    public init() {}
}

extension Pipeline.Analysis {
    /// The seconds around what a clip is about: the result on screen, or the strongest reaction, or else its ending.
    public func peak(_ c: Candidate, _ long: Double, from: Double? = nil) -> ClosedRange<Double> {
        let room = c.duration; guard room > long else { return c.start...c.end }
        var a: Double
        if let from { a = from }
        else if let r = results(c.start, c.end).last { a = r.lowerBound - long * 0.68 }
        else if let e = signals.events(c.start, c.end).filter({ SoundEvent.human.contains($0.kind) && $0.start > c.start + 2 }).max(by: { $0.confidence < $1.confidence }) { a = e.start - long * 0.62 }
        else { a = c.end - long }
        a = min(c.end - long, max(c.start, a)); var b = a + long
        // Nobody should be cut off in a word, and starting after a short silence sounds intended.
        let w = words(c)
        let gaps = zip(w, w.dropFirst()).filter { $1.start - $0.end > 0.18 }.map { $1.start - 0.08 } + (w.first.map { [$0.start - 0.08] } ?? [])
        if let g = gaps.filter({ abs($0 - a) < 2 && $0 >= c.start }).min(by: { abs($0 - a) < abs($1 - a) }) { a = g } else if let x = w.first(where: { $0.start < a && $0.end > a }) { a = max(c.start, x.start - 0.04) }
        let ends = zip(w, w.dropFirst()).filter { $1.start - $0.end > 0.18 || $0.endsClause }.map { $0.0.end + 0.12 } + (w.last.map { [$0.end + 0.12] } ?? [])
        if let g = ends.filter({ abs($0 - b) < 2 && $0 <= c.end + 0.2 && $0 > a + 3 }).min(by: { abs($0 - b) < abs($1 - b) }) { b = min(c.end, g) } else if let x = w.first(where: { $0.start < b && $0.end > b }) { b = min(c.end, x.end + 0.05) }
        return a...max(a + 2, b)
    }
}

extension Pipeline {
    /// Seconds into a clip where a moment of `long` seconds shows more than a dark, still screen, as near to `around` as possible. Nil when it is fine as it is, or nothing is better. `g` holds two looks a second.
    static func livelier(_ g: [[Double]], around: Double, long: Double) -> Double? {
        let n = Int(long * 2), last = g.count - n; guard last > 0 else { return nil }
        func dead(_ i: Int) -> Double { emptiness(Array(g[i..<(i + n)])) }
        let now = min(last, max(0, Int((around * 2).rounded()))), was = dead(now); guard was > 0.35 else { return nil }
        func cost(_ i: Int) -> Double { max(0, dead(i) - 0.2) * 40 + Double(abs(i - now)) * 0.25 }
        guard let best = (0...last).min(by: { cost($0) < cost($1) }), dead(best) < was - 0.2 else { return nil }
        return Double(best) / 2
    }
    /// Renders each moment like a clip of its own, then joins them with straight cuts, which suit fast edits best.
    public func montage(_ a: Analysis, clips: [Candidate], _ m: Montage, settings: ExportSettings, to folder: URL) async throws -> URL {
        guard clips.count >= 2 else { throw PulsoError("A montage needs at least two clips.") }
        let list = m.order == .time ? clips.sorted { $0.start < $1.start } : clips.sorted { $0.scores.overall < $1.scores.overall }
        let tmp = FileManager.default.temporaryDirectory.appending(path: "pulso-montage-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: tmp) }
        var parts: [URL] = [], s = settings; s.extras.outro = nil; s.tighten = false
        s.music = nil; s.musicFile = nil // one piece of music over the whole video, not a new start at every cut
        for (i, c) in list.enumerated() {
            try Task.checkCancellation()
            var one = c, r = a.peak(c, m.each)
            // The loudest seconds can fall on a black screen after a loss. If the clip has seconds with something to see, those are better.
            if c.duration > m.each, let better = Self.livelier(try grids(a.project.source, a.project.info, c), around: r.lowerBound - c.start, long: m.each) { log("montage: \(c.id) moved off a dark, still screen by \(Int(c.start + better - r.lowerBound)) s"); r = a.peak(c, m.each, from: c.start + better) }
            one.start = r.lowerBound; one.end = r.upperBound
            let line = m.order == .countdown ? "\(list.count - i). \(c.title)" : i == 0 ? m.title : ""; one.metadata.titles = [line]
            var set = s; set.titles = !line.isEmpty; set.title.duration = min(set.title.duration, 2.6)
            let u = tmp.appending(path: "\(i).mp4")
            _ = try await ClipRenderer.render(a.job(one, set), to: u) { [onProgress] f in onProgress(Progress(stage: .rendering, fraction: (Double(i) + f) / Double(list.count + 1), detail: c.title)) }
            parts.append(u)
        }
        let name = Self.safeName(m.title.isEmpty ? "Montage of \(a.project.title)" : m.title), out = Self.free(folder.appending(path: name), mine: nil).appendingPathExtension("mp4"), joined = tmp.appending(path: "all.mp4")
        let n = parts.count, graph = parts.indices.map { "[\($0):v]setsar=1,fps=\(s.fps),format=yuv420p[v\($0)];[\($0):a]aresample=48000,aformat=channel_layouts=stereo[a\($0)]" }.joined(separator: ";")
        try await ffmpeg(parts.flatMap { ["-i", $0.path] } + ["-filter_complex", graph + ";" + parts.indices.map { "[v\($0)][a\($0)]" }.joined() + "concat=n=\(n):v=1:a=1[v][s]", "-map", "[v]", "-map", "[s]", "-c:v", "h264_videotoolbox", "-b:v", "\(s.bitrate)", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", joined.path])
        if settings.music != nil || settings.musicFile != nil {
            let long = try await probe(joined).duration, voice = tmp.appending(path: "voice.wav"), wav = tmp.appending(path: "mix.wav"), mixed = tmp.appending(path: "mixed.mp4")
            try await ffmpeg(["-i", joined.path, "-vn", "-ac", "2", "-ar", "48000", "-c:a", "pcm_f32le", voice.path])
            var c = Composition(); c.width = s.size.width; c.height = s.size.height; c.fps = s.fps
            c.sound.voice = voice; c.sound.voiceLevel = settings.voiceLevel; c.sound.music = settings.music; c.sound.musicFile = settings.musicFile; c.sound.musicLevel = settings.musicLevel
            try await Mixer.mix(c, to: wav, in: tmp, duration: long, loudness: s.loudness)
            try await ffmpeg(["-i", joined.path, "-i", wav.path, "-map", "0:v:0", "-map", "1:a:0", "-c:v", "copy", "-t", String(format: "%.4f", long), "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", mixed.path])
            _ = try FileManager.default.replaceItemAt(joined, withItemAt: mixed)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: out.path) { _ = try FileManager.default.replaceItemAt(out, withItemAt: joined) } else { try FileManager.default.moveItem(at: joined, to: out) }
        if let o = settings.extras.outro { try await Extras.append(o, to: out, settings) }
        // The same three things that would be noticed first: it plays, it has sound, and nothing is missing.
        let done = try await probe(out), want = try await parts.asyncSum { try await probe($0).duration }
        guard done.hasVideo, done.hasAudio, done.duration > want - 0.5 else { throw PulsoError("The montage came out incomplete (\(clock(done.duration)) of \(clock(want))). Nothing else was changed.") }
        onProgress(Progress(stage: .rendering, fraction: 1, detail: name)); return out
    }
}
private extension Array { func asyncSum(_ f: (Element) async throws -> Double) async rethrows -> Double { var t = 0.0; for x in self { t += try await f(x) }; return t } }
