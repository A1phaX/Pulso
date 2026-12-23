import Foundation

/// What people who already watched a recording did: the parts they replayed most, and when the live chat burst.
/// Only counts are kept. Names and messages are never stored.
public struct Audience: Codable, Sendable {
    /// One step of YouTube's "most replayed" graph, 0 to 1.
    public struct Heat: Codable, Hashable, Sendable { public var start: Double, end: Double, value: Double; public init(start: Double, end: Double, value: Double) { self.start = start; self.end = end; self.value = value } }
    public static let step = 5.0
    public var heat: [Heat] = []
    /// Chat messages in every five seconds, and how many of those were laughter, disbelief or a request for a clip.
    public var chat: [Int] = []
    public var excited: [Int] = []
    public init(heat: [Heat] = [], chat: [Int] = [], excited: [Int] = []) { self.heat = heat; self.chat = chat; self.excited = excited }
    public var isEmpty: Bool { heat.isEmpty && chat.isEmpty }

    public struct Peak: Codable, Hashable, Sendable {
        public var start: Double, end: Double, strength: Double, fromChat: Bool
        /// How many times busier than usual the chat was.
        public var times: Double
    }

    /// Parts that stand out from what surrounds them. The very beginning is replayed in every video, so it says nothing.
    public func peaks(duration: Double) -> [Peak] {
        var out: [Peak] = []
        let h = heat.filter { $0.start >= max(10, duration * 0.02) }
        if h.count >= 20 {
            let v = h.map(\.value), mean = v.reduce(0, +) / Double(v.count), sd = (v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(v.count)).squareRoot()
            if sd > 0.02 {
                for i in h.indices where v[i] >= mean + sd * 1.2 && v[i] >= (i > 0 ? v[i - 1] : 0) && v[i] >= (i + 1 < v.count ? v[i + 1] : 0) {
                    out.append(Peak(start: h[i].start, end: h[i].end, strength: min(1, (v[i] - mean) / sd / 4), fromChat: false, times: 1))
                }
            }
        }
        let c = rate
        if c.count >= 24, c.reduce(0, +) > 60 {
            let base = usual(c)
            var i = 0
            while i < c.count {
                let z = (c[i] - base[i]) / (base[i] + 1).squareRoot()
                guard z >= 3, c[i] >= base[i] * 1.6 else { i += 1; continue }
                var j = i, top = i; while j + 1 < c.count, c[j + 1] > base[j + 1] * 1.25 { j += 1; if c[j] > c[top] { top = j } }
                let times = c[top] / max(0.5, base[top])
                out.append(Peak(start: Double(i) * Self.step, end: Double(j + 1) * Self.step, strength: min(1, (c[top] - base[top]) / (base[top] + 1).squareRoot() / 12), fromChat: true, times: times))
                i = j + 2
            }
        }
        return out.sorted { $0.strength > $1.strength }
    }

    /// Messages with laughter and shock count double, smoothed over fifteen seconds.
    private var rate: [Double] {
        let w = chat.indices.map { Double(chat[$0] + (excited.indices.contains($0) ? excited[$0] : 0)) }
        return w.indices.map { i in let r = max(0, i - 1)...min(w.count - 1, i + 1); return w[r].reduce(0, +) / Double(r.count) }
    }
    /// The middle value over the five minutes around each step.
    private func usual(_ c: [Double]) -> [Double] {
        stride(from: 0, to: c.count, by: 6).flatMap { i -> [Double] in let s = c[max(0, i - 30)...min(c.count - 1, i + 30)].sorted(); return [Double](repeating: s[s.count / 2], count: min(6, c.count - i)) }
    }

    /// How far a clip holds what the audience came back for, 0 to 1, with the reason in words.
    public func lift(_ a: Double, _ b: Double, duration: Double, peaks: [Peak]) -> (Double, [String]) {
        var most = 0.0, why: [String] = []
        // A step of the graph is a hundredth of the video, so in a long one it only says roughly where.
        if let p = peaks.filter({ !$0.fromChat && min($0.end, b) - max($0.start, a) > min($0.end - $0.start, b - a) * 0.4 }).max(by: { $0.strength < $1.strength }) { most = p.strength; why.append("One of the most replayed parts on YouTube") }
        // Chat answers a few seconds late, so a burst just after the clip is about the clip.
        if let p = peaks.filter({ $0.fromChat && $0.start > a + 3 && $0.start < b + 12 }).max(by: { $0.strength < $1.strength }) { most = max(most, p.strength); why.append(String(format: "The live chat was %.1f times busier than usual", p.times)) }
        return (most, why)
    }

    // MARK: Reading the chat file

    static let cheer: Set<String> = ["lol", "lmao", "lmfao", "lmaoo", "lmaooo", "haha", "hahaha", "hahahaha", "omg", "wtf", "bro", "w", "ww", "www", "wwww", "l", "ll", "nahh", "nah", "clip", "holy", "insane", "crazy", "pog", "poggers", "omegalul", "kekw", "lul", "gg", "ggs", "wow", "yoo", "yooo", "yoooo"]
    /// yt-dlp writes one line of JSON for every message. An unfinished file is read as far as it goes.
    static func read(_ file: URL, duration: Double) throws -> Audience {
        var a = Audience(); a.chat = [Int](repeating: 0, count: Int(duration / step) + 1); a.excited = a.chat
        guard let f = fopen(file.path, "r") else { throw PulsoError("The chat file could not be opened.") }; defer { fclose(f) }
        var line: UnsafeMutablePointer<CChar>?, size = 0, last = 0; defer { free(line) }
        while case let n = getline(&line, &size, f), n > 0 {
            autoreleasepool {
                guard let line, let j = try? JSONSerialization.jsonObject(with: Data(bytesNoCopy: line, count: n, deallocator: .none)) as? [String: Any], let r = j["replayChatItemAction"] as? [String: Any], let ms = (r["videoOffsetTimeMsec"] as? String).flatMap(Double.init) else { return }
                let i = Int(ms / 1000 / step); guard i >= 0, i < a.chat.count, ms > 0 else { return }
                for x in r["actions"] as? [[String: Any]] ?? [] {
                    guard let t = ((x["addChatItemAction"] as? [String: Any])?["item"] as? [String: Any])?["liveChatTextMessageRenderer"] as? [String: Any] else { continue }
                    a.chat[i] += 1; last = max(last, i)
                    let runs = (t["message"] as? [String: Any])?["runs"] as? [[String: Any]] ?? [], text = runs.compactMap { $0["text"] as? String }.joined(separator: " ")
                    let laughs = runs.contains { (($0["emoji"] as? [String: Any])?["emojiId"] as? String).map { ["😂", "🤣", "💀", "😭", "😱", "🔥"].contains($0) } ?? false }
                    if laughs || Timeline.words(text).contains(where: cheer.contains) { a.excited[i] += 1 }
                }
            }
        }
        // What was never fetched must not look like a quiet chat.
        a.chat = Array(a.chat.prefix(last + 1)); a.excited = Array(a.excited.prefix(last + 1))
        if a.chat.reduce(0, +) < 20 { a.chat = []; a.excited = [] }
        return a
    }
}

public extension RemoteSource {
    /// Reads a stream's chat replay and keeps only how busy it was. It arrives slowly, so whatever came in time is used.
    static func chat(_ v: RemoteVideo, seconds: Double) async throws -> Audience {
        let dir = FileManager.default.temporaryDirectory.appending(path: "pulso-chat-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try mayAsk(v.link)
        let work = Task { try await run(.ytdlp, common + ["--skip-download", "--write-subs", "--sub-langs", "live_chat", "-q", "-o", dir.appending(path: "c.%(ext)s").path, "--", v.link]) }
        let clock = Task { try await Task.sleep(for: .seconds(seconds)); work.cancel() }
        await withTaskCancellationHandler { do { _ = try await work.value } catch { log("chat: stopped early: \(error.localizedDescription)") } } onCancel: { work.cancel() }
        clock.cancel(); try Task.checkCancellation()
        guard let f = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).first(where: { $0.lastPathComponent.contains("live_chat") }) else { return Audience() }
        let a = try Audience.read(f, duration: v.duration)
        log("chat: \(a.chat.reduce(0, +)) messages up to \(clockText(Double(a.chat.count) * Audience.step)) of \(clockText(v.duration))"); return a
    }
    private static func clockText(_ s: Double) -> String { PulsoKit.clock(s) }
}

/// Finding a moment someone describes in their own words.
enum Lookup {
    struct Passage { var range: ClosedRange<Int>; var text: String; var score: Double }
    static let small: Set<String> = ["the", "a", "an", "when", "where", "he", "she", "they", "it", "i", "we", "you", "his", "her", "their", "is", "was", "are", "were", "of", "to", "in", "on", "at", "and", "or", "that", "this", "with", "for", "from", "about", "moment", "part", "clip", "find", "show", "me", "him", "them", "gets", "get", "got", "says", "say", "said", "talks", "talk", "talking", "off", "up", "down", "by", "as", "has", "had", "have", "how", "what", "why", "who"]

    /// Stretches of about half a minute with what is said, seen and written in them, best match first.
    static func passages(_ query: String, _ line: Timeline, like: ((String, String) -> Double?)? = nil) -> [Passage] {
        let s = line.sentences; guard !s.isEmpty else { return [] }
        let stem = { (w: String) -> String in var w = w; for e in ["ing", "ed", "es", "s"] where w.count > e.count + 3 && w.hasSuffix(e) { w.removeLast(e.count); break }; return w }
        let ask = Set(Timeline.words(query).filter { !small.contains($0) }.map(stem)); guard !ask.isEmpty else { return [] }
        var out: [Passage] = [], i = 0
        while i < s.count {
            var j = i; while j + 1 < s.count, s[j + 1].end - s[i].start <= 28 { j += 1 }
            let a = s[i].start, b = s[j].end, said = s[i...j].map(\.text).joined(separator: " ")
            let seen = line.sight.scenes(a, b).map(\.text).joined(separator: " "), shown = line.banners.filter { $0.start < b && $0.end > a }.map(\.text).joined(separator: " ")
            out.append(Passage(range: i...j, text: said + (shown.isEmpty ? "" : " [on screen: \(shown.prefix(160))]") + (seen.isEmpty ? "" : " [seen: \(seen.prefix(240))]"), score: 0))
            var n = i + 1; while n < s.count, s[n].start - a < 12 { n += 1 }; i = n
        }
        // A word that is everywhere in the recording says little about where.
        let have = out.map { Set(Timeline.words($0.text).map(stem)) }, total = Double(out.count)
        let worth = Dictionary(uniqueKeysWithValues: ask.map { w in (w, log2(1 + total / (1 + Double(have.filter { $0.contains(w) }.count)))) }), full = max(0.1, worth.values.reduce(0, +))
        for k in out.indices { out[k].score = ask.reduce(0) { $0 + (have[k].contains($1) ? worth[$1]! : 0) } / full + (like?(query, out[k].text) ?? 0) }
        return out.sorted { $0.score > $1.score }
    }
}
