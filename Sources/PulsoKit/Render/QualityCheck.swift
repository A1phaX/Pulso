import CoreGraphics
import Foundation
import Vision

public struct QualityReport: Codable, Sendable {
    public struct Check: Codable, Sendable { public var name: String; public var passed: Bool; public var detail: String }
    public var checks: [Check] = []
    public var passed: Bool { checks.allSatisfy(\.passed) }
}

public enum QualityCheck {
    /// Measures the finished file. `transcriber` listens to it again, so caption timing is compared with the exported sound.
    public static func run(_ file: URL, job: RenderJob, title: CGRect? = nil, whole: Bool = false, transcriber: (any Transcriber)?, locale: String) async throws -> QualityReport {
        var r = QualityReport()
        func add(_ n: String, _ ok: Bool, _ d: String) { r.checks.append(.init(name: n, passed: ok, detail: d)) }
        let m = try await probe(file, countFrames: true), size = job.settings.size, fps = Double(job.settings.fps)
        add("Resolution", m.width == size.width && m.height == size.height, "\(m.width)x\(m.height), \(job.settings.aspect.rawValue)")
        add("Encoding", m.videoCodec == "h264" && (!(job.info.hasAudio || job.settings.mixesSound) || m.audioCodec == "aac"), "\(m.videoCodec) + \(m.audioCodec.isEmpty ? "no audio" : m.audioCodec)")
        add("Duration", abs(m.duration - job.duration) < 0.12, String(format: "%.2f s, expected %.2f s", m.duration, job.duration))
        let want = Int((job.duration * fps).rounded())
        add("Frames", m.frames == want, "\(m.frames) of \(want)")

        let v = try await PulsoKit.run(.ffmpeg, ["-hide_banner", "-nostdin", "-i", file.path, "-map", "0:v", "-vf", "scale=270:-2,blackdetect=d=0.4:pix_th=0.06", "-f", "null", "-"]).err
        let black = v.components(separatedBy: "black_start:").count - 1
        // A recording that goes black by itself, as a game does after a death, is shown as it is.
        // Shown whole, the picture fills only part of the frame, so the same few lines are a smaller share of it.
        let part = Double(size.width) * Double(job.info.height) / Double(max(1, job.info.width)) / Double(size.height), dark = whole ? max(0.8, 1 - 0.02 / max(0.05, min(1, part))) : 0.98
        let own = black == 0 ? 0 : try await blackSections(job.source, start: job.start, duration: job.span, dark: dark).filter { b in b.upperBound - b.lowerBound > 0.35 && !job.skips.contains { $0.lowerBound <= b.lowerBound && $0.upperBound >= b.upperBound } }.count
        add("Picture", black <= own && !v.contains("Error"), black == 0 ? "No black sections" : black <= own ? "Black only where the recording is" : "\(black) black section(s)")

        // A picture that stops while the recording moves on is a fault. A still recording is not.
        let still = try await stillness(file, 0, m.duration), before = try await stillness(job.source, job.start, job.span)
        add("Picture keeps moving", still < max(1.2, before + 0.8), still < 1.2 ? "Never stands still for long" : String(format: "Stands still for %.1f s, the recording for %.1f s", still, before))

        // One black frame at the end is too short for the search above, and it is the frame a paused or looping player shows.
        let ends = try [0, max(0, m.duration - 1.5 / fps)].map { t in try FrameReader(file, start: t, duration: 0.2, width: 320, height: max(2, m.height * 320 / max(1, m.width)), fps: fps).next().map { b in let g = lumaGrid(b, columns: 32, rows: 32); return Double(g.filter { $0 > 28 }.count) / Double(g.count) } }
        let lit = (ends[0] ?? 0) > 0.05 && (ends[1] ?? 0) > 0.05
        add("First and last frame", lit, lit ? "Both show the picture" : (ends[1] ?? 0) <= 0.05 ? "The last frame is black" : "The first frame is black")

        let open = try opening(file, 0, m, hiding: title), source = try opening(job.source, job.start, job.info, hiding: nil)
        add("Opening", open.light > 12 && (open.movement > 0.25 || source.movement < 0.8), open.light <= 12 ? "The first frame is black" : open.movement > 0.25 ? "Moving footage from the first frame" : source.movement < 0.8 ? "The source itself is still here" : "The opening looks frozen")
        if !job.title.isEmpty {
            let d = job.settings.title.duration, during = try words(file, min(1, d / 2), m), after = try words(file, d + 0.15, m), want = Timeline.words(job.title).filter { $0.count > 2 }
            func share(_ w: Set<String>) -> Double { want.isEmpty ? 1 : Double(want.filter { x in w.contains { Timeline.distance($0, x) <= x.count / 4 } }.count) / Double(want.count) }
            add("Opening title", share(during) >= 0.5, "\(Int(share(during) * 100))% of its words read back from the picture")
            if job.settings.captions, job.duration > d + 1 {
                let c = CaptionRenderer(words: job.clipWords, style: job.settings.style, canvas: CGSize(width: size.width, height: size.height))
                let later = c.blocks.filter { $0.start >= d && $0.words.contains { $0.bare.count > 3 } && $0.end - $0.start > 0.4 }
                if !later.isEmpty {
                    var seen = 0; let sample = [0, later.count / 2, later.count - 1].map { later[$0] }
                    for b in sample { let w = try words(file, (b.start + b.end) / 2, m); if b.words.contains(where: { x in x.bare.count > 3 && w.contains { Timeline.distance($0, x.bare) <= x.bare.count / 3 } }) { seen += 1 } }
                    add("Captions after the title", seen >= 1, "\(seen) of 3 samples read back from the picture")
                }
            }
            // Captions can say the same words as the title, so only words that are not being spoken then count.
            let spoken = job.settings.captions ? job.clipWords.filter { $0.end > d - 3 && $0.start < d + 3 }.map(\.bare) : [], own = want.filter { x in !spoken.contains { Timeline.distance($0, x) <= x.count / 4 } }
            let left = own.isEmpty ? 0 : Double(own.filter { x in after.contains { Timeline.distance($0, x) <= x.count / 4 } }.count) / Double(own.count)
            if job.duration > d + 0.5 { add("Title leaves", left < 0.5 || left < share(during) * 0.6, left < 0.5 ? "Gone after \(d.formatted()) s" : "Still visible after \(d.formatted()) s") }
        }

        if job.info.hasAudio {
            add("Sound and picture length", abs(m.audioDuration - m.videoDuration) < 0.08, String(format: "%.0f ms apart", abs(m.audioDuration - m.videoDuration) * 1000))
            let a = try await PulsoKit.run(.ffmpeg, ["-hide_banner", "-nostdin", "-i", file.path, "-map", "0:a", "-af", "ebur128=peak=true", "-f", "null", "-"]).err
            func value(_ k: String) -> Double? { a.range(of: k, options: .backwards).flatMap { Double(a[$0.upperBound...].split(whereSeparator: \.isWhitespace).first ?? "") } }
            let lufs = value("I:") ?? -99, peak = value("Peak:") ?? 0
            // Words with no sound under them mean the sound was lost or cut away.
            let q = try await PulsoKit.run(.ffmpeg, ["-hide_banner", "-nostdin", "-i", file.path, "-map", "0:a", "-af", "silencedetect=noise=-55dB:d=0.35", "-f", "null", "-"]).err, gaps = silences(q, until: m.duration)
            if job.settings.voiceLevel > 0.1 {
                let lost = job.clipWords.filter { w in !w.text.contains("*") && gaps.contains { $0.lowerBound < w.start - 0.02 && $0.upperBound > w.end + 0.02 } }.count
                add("No missing speech", lost <= job.words.count / 50, lost == 0 ? "Sound under every word" : "\(lost) word(s) fall in silence")
            }
            // Very dynamic recordings stop short of the target to avoid clipping.
            add("Loudness", abs(lufs - job.settings.loudness) < 3 && peak <= -0.5, String(format: "%.1f LUFS, peak %.1f dB", lufs, peak))
        }
        if job.settings.captions, !job.words.isEmpty {
            let c = CaptionRenderer(words: job.clipWords, style: job.settings.style, canvas: CGSize(width: size.width, height: size.height))
            let outside = c.blocks.indices.filter { !c.safe.insetBy(dx: -4, dy: -4).contains(c.bounds($0)) }.count
            add(job.settings.style.x == nil ? "Captions in safe area" : "Captions inside the picture", outside == 0, outside == 0 ? "All \(c.blocks.count) blocks" : "\(outside) block(s) outside")
            let fast = c.blocks.filter { Double($0.text.count) / max(0.1, $0.end - $0.start) > 32 }.count
            add("Captions readable", Double(fast) <= Double(c.blocks.count) * 0.12, "\(fast) of \(c.blocks.count) blocks pass quickly")
            if let transcriber, job.info.hasAudio {
                let wav = FileManager.default.temporaryDirectory.appending(path: "pulso-\(UUID().uuidString).wav"); defer { try? FileManager.default.removeItem(at: wav) }
                try await extractAudio(file, to: wav, duration: m.duration)
                let heard = try await transcriber.transcribe(wav, locale: locale, progress: nil).words
                // A translation has none of the words that are heard, so its timing is checked through the words it came from.
                var spoken = job; if let h = job.heard { spoken.words = h; spoken.heard = nil }
                let offs = offsets(spoken.clipWords, heard).sorted()
                if offs.count >= 5 {
                    let mid = offs[offs.count / 2]
                    add("Caption timing", abs(mid) < 0.12, String(format: "%.0f ms typical offset across %d words", mid * 1000, offs.count))
                } else { add("Caption timing", true, "Too few words to measure") }
            }
        }
        return r
    }

    /// The longest time the picture does not change at all.
    static func stillness(_ file: URL, _ start: Double, _ duration: Double) async throws -> Double {
        let e = try await PulsoKit.run(.ffmpeg, ["-hide_banner", "-nostdin", "-ss", String(format: "%.3f", start), "-t", String(format: "%.3f", duration), "-i", file.path, "-map", "0:v:0", "-vf", "fps=10,scale=160:-2,freezedetect=n=-62dB:d=0.8", "-f", "null", "-"]).err
        let began = values(e, "freeze_start:"), long = values(e, "freeze_duration:"); return max(long.max() ?? 0, began.count > long.count ? duration - (began.last ?? duration) : 0)
    }
    static func values(_ t: String, _ k: String) -> [Double] { t.components(separatedBy: k).dropFirst().compactMap { Double($0.trimmingCharacters(in: .whitespaces).prefix { "0123456789.-".contains($0) }) } }
    static func silences(_ t: String, until end: Double) -> [ClosedRange<Double>] { let a = values(t, "silence_start:"), b = values(t, "silence_end:"); return a.enumerated().map { let e = $0.offset < b.count ? b[$0.offset] : end; return min($0.element, e)...e } }

    /// Brightness of the first frame, and how much the picture changes over the next second outside the title.
    static func opening(_ file: URL, _ start: Double, _ m: MediaInfo, hiding: CGRect?) throws -> (light: Double, movement: Double) {
        let w = 320, h = max(2, m.height * w / max(1, m.width)), r = try FrameReader(file, start: start, duration: 1, width: w, height: h, fps: 5), C = 32, R = 32
        var first: Double?, last: [Double]?, most = 0.0
        while let b = try r.next() {
            let g = lumaGrid(b, columns: C, rows: R)
            if first == nil { first = g.max() }
            if let last {
                let kept = g.indices.filter { i in hiding.map { !$0.insetBy(dx: -0.05, dy: -0.05).contains(CGPoint(x: (Double(i % C) + 0.5) / Double(C), y: (Double(i / C) + 0.5) / Double(R))) } ?? true }
                most = max(most, kept.reduce(0) { $0 + abs(g[$1] - last[$1]) } / Double(max(1, kept.count)))
            }
            last = g
        }
        return (first ?? 0, most)
    }
    /// The words visible at one moment of the finished clip.
    static func words(_ file: URL, _ t: Double, _ m: MediaInfo) throws -> Set<String> {
        guard let b = try FrameReader(file, start: t, duration: 0.2, width: m.width, height: m.height, fps: 10).next() else { return [] }
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = false
        try VNImageRequestHandler(cvPixelBuffer: b).ask([r])
        return Set((r.results ?? []).compactMap { $0.topCandidates(1).first?.string }.flatMap(Timeline.words))
    }

    /// Start-time differences for words that both lists contain in the same order.
    static func offsets(_ a: [Word], _ b: [Word]) -> [Double] {
        let x = a.map(\.bare), y = b.map(\.bare)
        guard !x.isEmpty, !y.isEmpty else { return [] }
        var t = [[Int]](repeating: [Int](repeating: 0, count: y.count + 1), count: x.count + 1)
        for i in x.indices.reversed() { for j in y.indices.reversed() { t[i][j] = x[i] == y[j] ? t[i + 1][j + 1] + 1 : max(t[i + 1][j], t[i][j + 1]) } }
        var i = 0, j = 0, out: [Double] = []
        while i < x.count, j < y.count {
            if x[i] == y[j] { out.append(b[j].start - a[i].start); i += 1; j += 1 } else if t[i + 1][j] >= t[i][j + 1] { i += 1 } else { j += 1 }
        }
        return out
    }
}
