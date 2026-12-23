import Foundation
import NaturalLanguage

/// Everything known about a recording, in one order: what is said, heard, shown on screen and seen.
public struct Timeline: Sendable {
    public var sentences: [Sentence] { didSet { parts = Parts() } }
    public var signals: Signals
    public var sight: Sight
    public var recording: String
    /// On-screen words that tell the story, without logos and shirts that are always in view.
    public let banners: [ScreenText]
    /// The channel the recording comes from, which usually names the main person.
    public var channel: String? = nil
    public var chapters: [Chapter] = [] { didSet { parts = Parts() } }
    /// Where new parts begin is asked for thousands of times while clips are fitted, so it is worked out once.
    private final class Parts: @unchecked Sendable { let lock = NSLock(); var at: [Int]? }
    private var parts = Parts()

    public init(sentences: [Sentence], signals: Signals, sight: Sight, recording: String = "") {
        self.sentences = sentences; self.signals = signals; self.sight = sight; self.recording = recording
        banners = Self.telling(sight.texts, recording: recording)
    }

    static let results: Set<String> = ["victory", "defeat", "defeated", "winner", "wins", "win", "loses", "loser", "lost", "won", "champion", "knockout", "ko", "goal", "eliminated", "wasted", "busted", "passed", "failed", "complete", "completed", "success", "gameover", "died", "winners", "checkmate", "defused", "slain"]
    static func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
    static func isResult(_ s: String) -> Bool { let w = words(s); return w.contains(where: results.contains) || w.joined() == "ko" || ["gameover", "victoryroyale", "youdied", "1stplace", "newrecord", "highscore", "youwin", "youlose"].contains { w.joined().contains($0) } }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b); var row = Array(0...b.count)
        for i in 0..<a.count {
            var prev = row[0]; row[0] = i + 1
            for j in 0..<b.count { let c = row[j + 1]; row[j + 1] = min(c + 1, row[j] + 1, prev + (a[i] == b[j] ? 0 : 1)); prev = c }
        }
        return row[b.count]
    }

    /// Drops text that keeps coming back, allowing for misreadings, and scraps too small or garbled to mean anything.
    /// Player lists and tiny labels are often misread as things like "nerI" or "GORIen+50". Those must not become names.
    static func isGarbled(_ t: String, _ names: Set<String>) -> Bool {
        t.split(whereSeparator: { " ,|/".contains($0) }).contains { p in
            let w = String(p).trimmingCharacters(in: .punctuationCharacters); guard w.count >= 3, !names.contains(w.lowercased()) else { return false }
            let mixed = w.range(of: #"[a-z][A-Z]+$|[A-Z]{2,}[a-z]{2,}|[A-Za-z]\+?[0-9]{2,}$|[À-ÿ]"#, options: .regularExpression) != nil
            return mixed
        }
    }
    /// A sign read while it is partly out of view: "ROBOTI" when "ROBOTICS" is read elsewhere. Short forms that are words
    /// themselves, such as "ROBOT" or "FIGHT", stay.
    static func isCutOff(_ t: String, _ seen: Set<String>, isWord: (String) -> Bool) -> Bool {
        words(t).contains { w in w.count >= 5 && !isWord(w) && seen.contains { $0.count > w.count && $0.count <= w.count + 4 && $0.hasPrefix(w) } }
    }
    /// A place stamp, a serial number or a run of misread digits. Scores and distances are shorter.
    static func isStamp(_ t: String) -> Bool { let d = t.filter(\.isNumber).count; return d >= 5 && d > t.filter(\.isLetter).count }
    static func telling(_ all: [ScreenText], recording: String) -> [ScreenText] {
        let all = all.filter { !isStamp($0.text) }
        let names = Set(words(recording))
        let keys = all.map { words($0.text).joined() }, seen = Set(all.flatMap { words($0.text) }), known = NLEmbedding.wordEmbedding(for: .english)
        return all.indices.filter { i in
            let k = keys[i], t = all[i]
            guard k.count >= 3 || k == "ko", k.count <= 60 else { return false }
            if isResult(t.text) { return true }
            if isGarbled(t.text, names) { return false }
            if let known, isCutOff(t.text, seen, isWord: { known.contains($0) || names.contains($0) }) { return false }
            let near = all.indices.filter { j in abs(keys[j].count - k.count) <= 3 && distance(keys[j], k) <= max(1, k.count / 3) }
            let spread = Set(near.map { Int(all[$0].start / 20) }).count
            if spread >= 4, !words(t.text).contains(where: names.contains) { return false }
            return t.size >= 0.05 || (t.size >= 0.02 && words(t.text).count >= 2 && t.text.rangeOfCharacter(from: .lowercaseLetters) == nil)
        }.map { all[$0] }
    }

    public struct Line: Sendable {
        public enum Kind: Sendable { case said(Int), screen, heard, seen }
        public var time: Double, kind: Kind, text: String
    }

    /// The timeline between two moments. Repeated banners appear once.
    public func lines(_ a: Double, _ b: Double) -> [Line] {
        var out: [Line] = sentences.indices.filter { sentences[$0].end > a && sentences[$0].start < b && sentences[$0].isClear }.map { Line(time: sentences[$0].start, kind: .said($0), text: "SAID: \(sentences[$0].text)") }
        var shown = Set<String>()
        for t in banners where t.start < b && t.end > a { if shown.insert(Self.words(t.text).joined()).inserted { out.append(Line(time: t.start, kind: .screen, text: "ON SCREEN: \(t.text)")) } }
        for e in signals.events(a, b) where e.kind != .music { out.append(Line(time: e.start, kind: .heard, text: "HEARD: \(e.kind.rawValue)")) }
        for n in sight.scenes(a, b) { out.append(Line(time: max(a, n.start), kind: .seen, text: "SEEN: \(n.text)")) }
        return out.sorted { $0.time < $1.time }
    }

    public func text(_ a: Double, _ b: Double, limit: Int = 4200, seen: Bool = true) -> String {
        var out = ""
        for l in lines(a, b) where seen || !l.text.hasPrefix("SEEN") { let s = "\(Int(l.time - a))s \(l.text)\n"; if out.count + s.count > limit { break }; out += s }
        return out
    }
}

// MARK: What is established

/// Who came out on top, according to the recording itself.
public struct Outcome: Hashable, Sendable {
    public var won = false, lost = false
    public init(won: Bool = false, lost: Bool = false) { self.won = won; self.lost = lost }
}

public extension Timeline {
    private static let lossWords = #"\b(i|we)('ve| have)?( just| really| actually| literally)? (lost|got beat|got destroyed|failed)\b|\bi can'?t beat\b|\bbeat me\b"#
    private static let winWords = #"\b(i|we)('ve| have)?( just| really| actually| literally| finally)? (won|win|beat|did it|made it)\b"#
    static func says(_ t: String, _ pattern: String) -> Bool {
        let t = t.lowercased().replacingOccurrences(of: "’", with: "'")
        return !t.contains("if ") && !t.contains("?") && t.range(of: pattern, options: .regularExpression) != nil
    }

    static func states(_ t: String) -> Bool { says(t, lossWords) || says(t, winWords) }

    /// Results that are stated on screen or out loud, so titles and stories cannot turn them around.
    func facts(_ a: Double, _ b: Double) -> (lines: [String], outcome: Outcome) {
        var out: [String] = [], o = Outcome()
        let shown = banners.filter { $0.start < b && $0.end > a && Self.isResult($0.text) }
        for t in Set(shown.map(\.text)).sorted() {
            out.append("The screen shows the result: \(named(t))")
            let w = Set(Self.words(t))
            if !w.isDisjoint(with: ["defeat", "loses", "wasted", "failed", "eliminated", "died", "busted"]) { o.lost = true }
            if !w.isDisjoint(with: ["wins", "passed", "complete", "completed", "champion"]) { o.won = true }
        }
        for e in gameEvents(a, b).sorted(by: { $0.weight > $1.weight }).prefix(3) {
            out.append("The game shows: \(e.what)")
            if e.side == .good { o.won = true } else if e.side == .bad { o.lost = true }
        }
        for f in feats(a, b) { out.append("The game announces: \(f)") }
        for s in sentences where s.start < b && s.end > a && s.isClear {
            if Self.says(s.text, Self.lossWords) { o.lost = true; if out.count < 5 { out.append("Someone says: \u{201C}\(s.text)\u{201D}") } }
            else if Self.says(s.text, Self.winWords) { o.won = true; if out.count < 5 { out.append("Someone says: \u{201C}\(s.text)\u{201D}") } }
        }
        // A bare VICTORY names no winner. Speech decides; without speech it stays open.
        if o.lost && shown.contains(where: { Self.words($0.text).contains("victory") }) && !o.won { out.append("The person speaking lost, so the victory belongs to the opponent") }
        return (out, o)
    }

    /// Kill streaks a game announces for the player, best first. Games write these small, so banners miss them.
    func feats(_ a: Double, _ b: Double) -> [String] {
        let order = ["double kill", "triple kill", "quad kill", "quad feed", "fury kill", "multi kill", "mega kill", "ultra kill", "frenzy kill", "penta kill"]
        let shown = sight.texts.filter { $0.start < b && $0.end > a }.map { Self.words($0.text).joined(separator: " ").replacingOccurrences(of: "multikill", with: "multi kill").replacingOccurrences(of: "pentakill", with: "penta kill") }
        return order.filter { f in shown.contains { $0 == f || $0.hasPrefix(f + " ") || $0.hasSuffix(" " + f) } }.reversed().prefix(2).map { $0.capitalized }
    }

    /// Who the main person is, when the channel's name also appears in the title or stands alone.
    var hero: String? {
        guard let c = channel, !c.isEmpty else { return nil }
        let key = Self.words(c).joined(); guard key.count >= 3 else { return nil }
        // Prefer the spelling in the title.
        return recording.split(separator: " ").map { $0.trimmingCharacters(in: .punctuationCharacters) }.first { let k = $0.lowercased(); return k.count >= 4 && (k == key || key.contains(k) && k.count * 10 >= key.count * 7) } ?? nil
    }

    /// On-screen text often shortens a name: "SPEED LOSES" is about iShowSpeed, not about being fast.
    func named(_ t: String) -> String {
        guard let hero else { return t }
        return t.split(separator: " ", omittingEmptySubsequences: false).map { p in let k = p.lowercased().trimmingCharacters(in: .punctuationCharacters); return k.count >= 4 && hero.lowercased().hasSuffix(k) ? hero : String(p) }.joined(separator: " ")
    }

    /// What the viewer of the whole recording already knew: the chapter's name and the last things said and shown before the clip.
    func before(_ a: Double) -> [String] {
        guard let i = sentences.lastIndex(where: { $0.start <= a + 0.2 }) else { return [] }
        let start = sentences[act(around: i...i).lowerBound].start - 20
        var out: [String] = [], seen = Set<String>()
        if let hero { out.append("The main person is \(hero). When SEEN mentions a man or woman without a name, it is most likely \(hero)") }
        else if let channel, !channel.isEmpty { out.append("The channel is called \(channel)") }
        if speaksToChat(a - 5, a + 90) { out.append("\"Chat\" means the people watching the stream. It is not a person in the picture and must not be named as one") }
        let chapter = banners.filter { $0.start >= start && $0.start < a && $0.size >= 0.1 && !Self.isResult($0.text) && Self.words($0.text).joined().count >= 4 && seen.insert($0.text.lowercased()).inserted }
        if let game { out.append("The game is \(game.rawValue)") }
        // Words that appear together belong together: "STRONGEST" and "ROBOT" are one label.
        let labels = Dictionary(grouping: chapter, by: \.start).sorted { $0.key < $1.key }.map { $0.value.map(\.text).joined(separator: " ").capitalized }
        if !labels.isEmpty { out.append("Shown on screen earlier in this part, naming the activity: \(labels.prefix(4).joined(separator: ", "))") }
        // A challenge is usually explained once, at its beginning, which can be well before the clip.
        let fight = banners.contains { $0.start >= a - 3 && $0.start < a + 25 && Self.words($0.text).contains("fight") }
        if fight { out.append("The screen says FIGHT! as this begins, so this is a fight match with rounds") }
        let intro = sentences[act(around: i...i)].prefix(8).filter { $0.isClear && $0.end <= a - 40 && $0.words.count >= 5 }.prefix(5).map(\.text)
        if !intro.isEmpty { out.append("How this part began, which explains the activity: \(intro.joined(separator: " "))") }
        let said = sentences.filter { $0.isClear && $0.start >= max(start, a - 40) && $0.end <= a + 0.2 && $0.words.count >= 4 }.suffix(4).map(\.text)
        if !said.isEmpty { out.append("Said just before the clip: \(said.joined(separator: " "))") }
        return out
    }

    /// Sentence indexes where a new part of the recording begins: a chapter title appears, or someone moves on.
    func openings() -> [Int] { parts.lock.withLock { if let a = parts.at { return a }; let a = findOpenings(); parts.at = a; return a } }
    private func findOpenings() -> [Int] {
        var out = Set(sentences.indices.filter { Highlighter.changesSubject(sentences[$0]) })
        for t in banners where t.size >= 0.13 && !Self.isResult(t.text) && t.text.allSatisfy({ $0.isLetter || $0 == " " || $0 == "-" }) && t.text.count >= 4 && !Self.words(t.text).contains("round") {
            if let i = sentences.firstIndex(where: { $0.start >= t.start - 1 }), sentences[i].start - t.end < 20 { out.insert(i) }
        }
        for c in chapters.dropFirst() { if let i = sentences.firstIndex(where: { $0.start >= c.start - 1.5 }) { out.insert(i) } }
        return out.sorted()
    }

    /// The part of the recording that holds `core`.
    func act(around core: ClosedRange<Int>) -> ClosedRange<Int> {
        let o = openings(), first = o.last { $0 <= core.lowerBound } ?? 0, last = (o.first { $0 > core.upperBound } ?? sentences.count) - 1
        return first...max(core.upperBound, last)
    }
}
