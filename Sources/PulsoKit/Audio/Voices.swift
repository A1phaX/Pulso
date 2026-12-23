import Foundation

/// One stretch of speech by one person. `who` counts from 0, the person who speaks most in the whole recording.
public struct Turn: Codable, Hashable, Sendable { public var who: Int, start: Double, end: Double
    public init(who: Int, start: Double, end: Double) { self.who = who; self.start = start; self.end = end } }

/// Tells people apart by their voices. The model is downloaded once and then works without the internet.
public enum Voices {
    public static let size = "22 MB"
    static var folder: URL { Paths.tools.deletingLastPathComponent().appending(path: "models/voices") }
    public static var isReady: Bool { ["Segmentation", "Embedding", "FBank", "PldaRho"].allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: "speaker-diarization/\($0).mlmodelc/coremldata.bin").path) } }
    public static func fetch() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try await run(.voices, ["fetch", folder.path])
        guard isReady else { throw PulsoError("The voice model did not arrive whole. Check the internet connection and try again.") }
    }
    static func split(_ wav: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws -> [Turn] {
        guard isReady else { throw PulsoError("Colours for each speaker need a free voice model (\(size)). Turn the option on in Extras to get it.") }
        let r = try await run(.voices, ["split", folder.path, wav.path]) { l in
            let p = l.split(separator: " "); if p.count == 3, p[0] == "PROGRESS", let a = Double(p[1]), let b = Double(p[2]), b > 0 { progress?(min(1, a / b)) }
        }
        guard let l = String(decoding: r.out, as: UTF8.self).split(separator: "\n").last(where: { $0.hasPrefix("RESULT ") }) else { throw PulsoError("The voices could not be told apart.") }
        return ranked(try JSONDecoder().decode([Turn].self, from: Data(l.dropFirst(7).utf8)))
    }
    /// Numbers people by how much they speak, so the main speaker keeps the caption's own colour in every clip.
    static func ranked(_ t: [Turn]) -> [Turn] {
        var said: [Int: Double] = [:]; for x in t { said[x.who, default: 0] += x.end - x.start }
        let order = said.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        return t.map { Turn(who: order.firstIndex(of: $0.who)!, start: $0.start, end: $0.end) }.sorted { $0.start < $1.start }
    }
    /// Gives every word its speaker. A lone word inside someone else's sentence is taken as part of that sentence.
    static func mark(_ words: [Word], _ turns: [Turn]) -> [Word] {
        guard Set(turns.map(\.who)).count > 1 else { return words }
        var w = words, last: Int?
        for i in w.indices {
            var best: Int?, most = 0.0, near: Int?, gap = 0.6
            for t in turns where t.end > w[i].start - 0.6 && t.start < w[i].end + 0.6 {
                let o = min(t.end, w[i].end) - max(t.start, w[i].start)
                if o > most { most = o; best = t.who } else if o <= 0, -o < gap { gap = -o; near = t.who }
            }
            last = best ?? near ?? last; w[i].voice = last
        }
        if w.count > 2 { for i in 1..<(w.count - 1) where w[i].voice != w[i - 1].voice && w[i - 1].voice == w[i + 1].voice && !w[i - 1].endsSentence { w[i].voice = w[i - 1].voice } }
        return w
    }
    /// Quiet tints that stay readable on any picture. The main speaker keeps the caption's own colour.
    static let tints: [RGBA] = [RGBA(0xFFD98A), RGBA(0x9AD8F5), RGBA(0xB5E8B0), RGBA(0xF5B8C4), RGBA(0xD3C2F7)]
    static func tint(_ who: Int?) -> RGBA? { who.flatMap { $0 > 0 ? tints[($0 - 1) % tints.count] : nil } }
}
