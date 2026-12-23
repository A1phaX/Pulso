import CoreVideo
import Foundation
import Vision

/// Words shown in the picture: scoreboards, banners, game messages.
public struct ScreenText: Codable, Hashable, Sendable {
    public var start: Double, end: Double
    public var text: String
    /// Letter height as a share of the frame.
    public var size: Double
    public init(start: Double, end: Double, text: String, size: Double) { self.start = start; self.end = end; self.text = text; self.size = size }
}

/// What a short stretch of footage shows.
public struct SceneNote: Codable, Hashable, Sendable {
    public var start: Double, end: Double
    public var text: String
    public init(start: Double, end: Double, text: String) { self.start = start; self.end = end; self.text = text }
}

public struct Sight: Codable, Sendable {
    public var texts: [ScreenText] = []
    public var scenes: [SceneNote] = []
    public init(texts: [ScreenText] = [], scenes: [SceneNote] = []) { self.texts = texts; self.scenes = scenes }
    public func texts(_ a: Double, _ b: Double) -> [ScreenText] { texts.filter { $0.start < b && $0.end > a } }
    public func scenes(_ a: Double, _ b: Double) -> [SceneNote] { scenes.filter { min($0.end, b) - max($0.start, a) > min(9, (b - a) * 0.6) } }
}

public enum Eyes {
    struct Seen: Codable, Equatable { var time: Double; var text: String; var size: Double }
    /// What was read so far, so that a long recording never starts over.
    struct Part: Codable, Equatable { var frames = 0; var seen: [Seen] = [] }

    static func read(_ b: CVPixelBuffer) throws -> [(String, Double)] {
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = true; r.minimumTextHeight = 0.03
        try VNImageRequestHandler(cvPixelBuffer: b, options: [:]).ask([r])
        return (r.results ?? []).compactMap { o in
            // Glowing or shaking letters such as a big K.O. are read with less certainty, but there is hardly anything else they could be.
            guard let t = o.topCandidates(1).first, t.confidence >= 0.9 || (t.confidence >= 0.5 && o.boundingBox.height >= 0.12 && Timeline.isResult(t.string)) else { return nil }
            let s = t.string.trimmingCharacters(in: .whitespaces)
            return s.filter(\.isLetter).count >= 3 || (Timeline.isResult(s) && o.boundingBox.height > 0.1) || (s.count <= 3 && Int(s) != nil) ? (s, o.boundingBox.height) : nil
        }
    }

    /// How much of the picture's width a big result such as VICTORY takes up. Zero when there is none.
    static func resultWidth(_ b: CVPixelBuffer) throws -> Double {
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = true; r.minimumTextHeight = 0.05
        try VNImageRequestHandler(cvPixelBuffer: b, options: [:]).ask([r])
        return (r.results ?? []).filter { $0.boundingBox.height >= 0.07 && $0.topCandidates(1).first.map { $0.confidence >= 0.3 && Timeline.isResult($0.string) } == true }.map { Double($0.boundingBox.width) }.max() ?? 0
    }

    /// Where the biggest words added by an editor or a game stand, such as "LATER" or "SWITCHING SIDES". Small letters are more likely a shirt.
    static func bannerPlace(_ b: CVPixelBuffer) throws -> CGRect? {
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = false; r.minimumTextHeight = 0.06
        try VNImageRequestHandler(cvPixelBuffer: b, options: [:]).ask([r])
        return (r.results ?? []).filter { $0.boundingBox.height >= 0.085 && $0.topCandidates(1).first.map { $0.confidence >= 0.3 && isBanner($0.string) } == true }.map(\.boundingBox).max { $0.width < $1.width }
    }
    static func isBanner(_ t: String) -> Bool { let l = t.filter(\.isLetter); return l.count >= 4 && l == l.uppercased() && l.count * 3 >= t.filter { !$0.isWhitespace }.count * 2 }

    /// How much of the picture's width the video's own sentences take, or 0 without any. A caption-like single line does not count.
    static func cardWidth(_ b: CVPixelBuffer) throws -> Double {
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = false; r.minimumTextHeight = 0.02
        try VNImageRequestHandler(cvPixelBuffer: b, options: [:]).ask([r])
        let l = (r.results ?? []).filter { $0.boundingBox.height >= 0.022 && ($0.topCandidates(1).first.map { $0.confidence >= 0.3 && $0.string.split(separator: " ").count >= 3 } ?? false) }.map(\.boundingBox)
        guard l.count >= 2, let widest = l.max(by: { $0.width < $1.width }) else { return 0 }
        let near = l.filter { $0 != widest && $0.minX < widest.maxX && $0.maxX > widest.minX && abs($0.midY - widest.midY) < widest.height * 5 }
        return near.isEmpty ? 0 : Double(near.reduce(widest) { $0.union($1) }.width)
    }

    /// Reads on-screen words every `step` seconds. Identical neighbouring frames are read once.
    /// `from` is what an earlier, unfinished reading of the same recording kept, and `keep` receives the same about every hundred pictures.
    static func texts(_ src: URL, info: MediaInfo, duration: Double, step: Double = 2, from: Part = Part(), keep: ((Part) -> Void)? = nil, progress: (@Sendable (Double) -> Void)? = nil) throws -> [ScreenText] {
        var part = from, ended = Double(from.frames) * step >= duration, kept = from.frames
        let start = Double(from.frames) * step; if ended { return group(part.seen, step: step) }
        let w = min(960, info.width), r = try FrameReader(src, start: start, duration: duration - start, width: w, height: info.height * w / max(1, info.width), fps: 1 / step, keyframesOnly: step >= 6) // seconds apart, so the pictures the file stores whole are enough and nothing in between is decoded
        // Three frames are read at once, which keeps the decoder and the text recogniser both busy.
        final class Box: @unchecked Sendable { var found = [[(String, Double)]](repeating: [], count: 3); var failure: Error?; let lock = NSLock() }
        while !ended {
            try Task.checkCancellation()
            var batch: [CVPixelBuffer] = []
            while batch.count < 3 { try Task.checkCancellation(); if let b = try r.next() { batch.append(b) } else { ended = true; break } }
            let box = Box(), frames = batch
            DispatchQueue.concurrentPerform(iterations: frames.count) { k in
                autoreleasepool { do { let f = try read(frames[k]); box.lock.withLock { box.found[k] = f } } catch { box.lock.withLock { box.failure = error } } }
            }
            if let e = box.failure { keep?(part); throw e }
            for k in frames.indices { part.seen += box.found[k].map { Seen(time: Double(part.frames + k) * step, text: $0.0, size: $0.1) } }
            part.frames += frames.count; progress?(min(1, Double(part.frames) * step / max(step, duration)))
            if part.frames - kept >= 90, !Task.isCancelled { kept = part.frames; keep?(part) }
        }
        return group(part.seen, step: step)
    }
    /// Joins repeated sightings of one text into a span.
    static func group(_ seen: [Seen], step: Double) -> [ScreenText] {
        var out: [ScreenText] = []
        for s in seen {
            if let i = out.lastIndex(where: { $0.text.caseInsensitiveCompare(s.text) == .orderedSame && s.time - $0.end <= step * 1.5 }) { out[i].end = s.time + step; out[i].size = max(out[i].size, s.size) }
            else { out.append(ScreenText(start: s.time, end: s.time + step, text: s.text, size: s.size)) }
        }
        return out
    }

    public static let window = 24.0
    static let gap = 6.0

    /// Describes the given fixed windows of `window` seconds. Windows that fail are left out.
    public static func scenes(_ src: URL, windows: [Int], duration: Double, progress: (@Sendable (Double) -> Void)? = nil) async throws -> [Int: SceneNote] {
        guard !windows.isEmpty, Tool.eyes.path != nil else { return [:] }
        struct Request: Encodable { var id: Int; var gap: Double; var frames: [String] }
        struct Answer: Decodable { var id: Int; var text: String?; var error: String? }
        let tmp = FileManager.default.temporaryDirectory.appending(path: "pulso-eyes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: tmp) }
        var lines: [String] = []
        for w in windows {
            try await ffmpeg(["-ss", "\(Double(w) * window)", "-t", "\(window)", "-i", src.path, "-map", "0:V:0", "-vf", "fps=1/\(Int(gap)):start_time=0,scale=448:-2", "-q:v", "3", tmp.appending(path: "\(w)-%02d.jpg").path])
            let files = try FileManager.default.contentsOfDirectory(atPath: tmp.path).filter { $0.hasPrefix("\(w)-") }.sorted().map { tmp.appending(path: $0).path }
            if !files.isEmpty { lines.append(String(decoding: try JSONEncoder().encode(Request(id: w, gap: gap, frames: files)), as: UTF8.self)) }
        }
        let list = tmp.appending(path: "requests.jsonl"); try lines.joined(separator: "\n").write(to: list, atomically: true, encoding: .utf8)
        final class Counter: @unchecked Sendable { let lock = NSLock(); var n = 0; func add() -> Int { lock.withLock { n += 1; return n } } }
        let n = Counter(), total = Double(lines.count)
        // macOS sometimes ends the helper right at its start when memory is short. A moment later it runs.
        func ask() async throws -> Data {
            for wait in [2, 6] { do { return try await run(.eyes, [list.path]) { _ in progress?(min(1, Double(n.add()) / total)) }.out } catch let e as PulsoError { log("eyes: trying again: \(e.localizedDescription)"); try await Task.sleep(for: .seconds(wait)) } }
            return try await run(.eyes, [list.path]) { _ in progress?(min(1, Double(n.add()) / total)) }.out
        }
        let answers = try await ask()
        var out: [Int: SceneNote] = [:]
        for l in String(decoding: answers, as: UTF8.self).split(separator: "\n") {
            guard let a = try? JSONDecoder().decode(Answer.self, from: Data(l.utf8)) else { continue }
            if let t = a.text { out[a.id] = SceneNote(start: Double(a.id) * window, end: min(duration, Double(a.id + 1) * window), text: t.replacingOccurrences(of: "\n", with: " ")) } else { log("eyes: window \(a.id) not described: \(a.error ?? "")") }
        }
        return out
    }
}
