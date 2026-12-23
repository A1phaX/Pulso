import Foundation

/// The person's own version of the words in part of a recording, in source time. The transcript itself is never changed.
public struct Correction: Codable, Hashable, Sendable {
    public var start: Double, end: Double, words: [Word]
    public init(start: Double, end: Double, words: [Word]) { self.start = start; self.end = end; self.words = words }
    /// Corrected words where there are some, and the transcript everywhere else, so a longer cut still has captions.
    func apply(_ t: Transcript, _ a: Double, _ b: Double) -> [Word] {
        func mid(_ w: Word) -> Double { (w.start + w.end) / 2 }
        return (t.words(from: a, to: b).filter { mid($0) < start || mid($0) >= end } + words.filter { mid($0) >= a && mid($0) < b }).sorted { $0.start < $1.start }
    }
}

/// Changes to caption lines. Every function gives back all the words of the clip.
public enum CaptionEditing {
    /// Which words each line on screen is made of.
    public static func ranges(_ b: [CaptionBlock]) -> [Range<Int>] { var n = 0; return b.map { let r = n..<(n + $0.words.count); n = r.upperBound; return r } }

    /// New text for one line. Words that did not change keep their exact time, and new ones share the time of those they replace.
    public static func retype(_ words: [Word], _ r: Range<Int>, _ text: String) -> [Word] {
        let new = text.split(whereSeparator: \.isWhitespace).map(String.init), old = Array(words[r])
        guard !new.isEmpty else { return Array(words[..<r.lowerBound] + words[r.upperBound...]) }
        guard !old.isEmpty else { return words }
        if new.count == old.count { var w = words; for (i, t) in new.enumerated() { w[r.lowerBound + i].text = t; if t != old[i].text { w[r.lowerBound + i].confidence = 1 } }; return w }
        var head = 0, tail = 0
        while head < min(new.count, old.count), new[head] == old[head].text { head += 1 }
        while tail < min(new.count, old.count) - head, new[new.count - 1 - tail] == old[old.count - 1 - tail].text { tail += 1 }
        let from = head < old.count - tail ? old[head].start : head > 0 ? (old[head - 1].start + old[head - 1].end) / 2 : old[0].start
        let to = head < old.count - tail ? old[old.count - tail - 1].end : head < old.count ? (old[head].start + old[head].end) / 2 : old.last!.end
        var kept = Array(old[..<head]), rest = Array(old[(old.count - tail)...])
        let fresh = new[head..<(new.count - tail)]
        if !fresh.isEmpty {
            if head >= old.count - tail { // only added words: the neighbours make room
                if head > 0 { kept[head - 1].end = from }; if !rest.isEmpty { rest[0].start = max(rest[0].start, to) }
            }
            let sum = Double(fresh.reduce(0) { $0 + $1.count + 1 }), span = max(0.06 * Double(fresh.count), to - from); var t = from
            for f in fresh { let d = span * Double(f.count + 1) / sum; kept.append(Word(f, t, t + d)); t += d }
        }
        return Array(words[..<r.lowerBound]) + kept + rest + Array(words[r.upperBound...])
    }
    public static func split(_ words: [Word], after i: Int) -> [Word] { var w = words; if w.indices.contains(i) { w[i].cut = true }; return w }
    /// Keeps two neighbouring lines together as one, and nothing else with them.
    public static func join(_ words: [Word], _ a: Range<Int>, _ b: Range<Int>) -> [Word] {
        guard a.upperBound == b.lowerBound, !b.isEmpty, b.upperBound <= words.count else { return words }
        var w = words; for i in a.lowerBound..<(b.upperBound - 1) { w[i].cut = false }
        w[b.upperBound - 1].cut = true; if a.lowerBound > 0 { w[a.lowerBound - 1].cut = true }; return w
    }
    /// Whether two lines fit on screen together in this style.
    public static func fits(_ words: [Word], _ style: CaptionStyle) -> Bool { words.count <= max(1, style.wordsPerLine) * max(1, style.lines) && CaptionLayout.wrap(words, style) != nil }
    /// Moves one line earlier or later, never into its neighbours.
    public static func shift(_ words: [Word], _ r: Range<Int>, by d: Double) -> [Word] {
        guard !r.isEmpty else { return words }
        let low = r.lowerBound > 0 ? words[r.lowerBound - 1].end : -Double.infinity, high = r.upperBound < words.count ? words[r.upperBound].start : .infinity
        let m = max(min(0, low - words[r.lowerBound].start), min(max(0, high - words[r.upperBound - 1].end), d))
        var w = words; for i in r { w[i].start += m; w[i].end += m }; return w
    }
}
