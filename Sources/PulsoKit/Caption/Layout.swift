import Foundation

public struct CaptionBlock: Codable, Hashable, Sendable {
    public var lines: [[Word]]
    public var start: Double, end: Double
    public var words: [Word] { lines.flatMap { $0 } }
    public var text: String { lines.map { $0.map(\.text).joined(separator: " ") }.joined(separator: "\n") }
}

public enum CaptionLayout {
    /// Words that lean on the next one. Breaking after them reads badly.
    static let leaning: Set<String> = ["a", "an", "the", "to", "of", "in", "on", "at", "for", "with", "and", "or", "but", "my", "your", "his", "her", "their", "our", "is", "are", "was", "were", "i", "we", "they", "he", "she", "that", "if", "as", "by", "from", "not", "very", "so", "it's", "i'm"]

    /// Times are relative to the clip.
    public static func blocks(_ words: [Word], style: CaptionStyle) -> [CaptionBlock] {
        let n = words.count
        guard n > 0 else { return [] }
        let cap = max(1, style.wordsPerLine) * max(1, style.lines)
        // Shortest path over break positions, so one good break never forces a bad one later.
        var cost = [Double](repeating: .infinity, count: n + 1), from = [Int](repeating: 0, count: n + 1); cost[0] = 0
        for i in 0..<n where cost[i] < .infinity {
            for j in (i + 1)...min(n, i + cap) {
                let group = Array(words[i..<j])
                guard j == i + 1 || wrap(group, style) != nil else { break }
                if j > i + 1, words[j - 2].cut == true || words[j - 2].voice != words[j - 1].voice { break } // two people never share a caption
                var c = 1.0
                for k in i..<(j - 1) {
                    if words[k].endsSentence { c += 3 } else if words[k].endsClause { c += 0.5 }
                    let gap = words[k + 1].start - words[k].end; if gap > 0.35 { c += min(4, gap * 3) }
                }
                if j < n, let own = words[j - 1].cut { c += own ? -2 : 40 }
                else if j < n {
                    if words[j - 1].endsSentence { c -= 0.6 } else if words[j - 1].endsClause { c -= 0.4 }
                    else if leaning.contains(words[j - 1].bare) { c += 0.9 }
                }
                let d = words[j - 1].end - words[i].start
                if d < 0.5 { c += (0.5 - d) * 2 }
                if d > 3.5 { c += d - 3.5 }
                if cost[i] + c < cost[j] { cost[j] = cost[i] + c; from[j] = i }
            }
        }
        var cuts: [Int] = [], at = n
        while at > 0 { cuts.append(at); at = from[at] }
        cuts.reverse()
        var out: [CaptionBlock] = [], i = 0
        for j in cuts {
            let g = Array(words[i..<j]); i = j
            out.append(CaptionBlock(lines: wrap(g, style) ?? [g], start: g[0].start, end: g.last!.end))
        }
        for k in out.indices { // stay up through short gaps, linger briefly before long ones
            let next = k + 1 < out.count ? out[k + 1].start : .infinity
            out[k].end = next - out[k].end < 0.4 ? next : min(next, max(out[k].end + 0.25, out[k].start + 0.6))
        }
        return out
    }

    /// Splits words into the fewest, most even lines. Nil if they do not fit.
    static func wrap(_ w: [Word], _ s: CaptionStyle) -> [[Word]]? {
        func length(_ x: ArraySlice<Word>) -> Int { x.reduce(-1) { $0 + $1.text.count + 1 } }
        func fits(_ x: ArraySlice<Word>) -> Bool { x.count == 1 || (x.count <= s.wordsPerLine && length(x) <= s.charactersPerLine) }
        func best(_ from: Int, _ lines: Int) -> (Double, [[Word]])? {
            if lines == 1 { return fits(w[from...]) ? (Double(length(w[from...]) * length(w[from...])), [Array(w[from...])]) : nil }
            var b: (Double, [[Word]])?
            for k in (from + 1)..<max(from + 2, w.count) where k < w.count && fits(w[from..<k]) {
                guard let r = best(k, lines - 1) else { continue }
                let l = Double(length(w[from..<k])), c = l * l + r.0 + (leaning.contains(w[k - 1].bare) ? 40 : 0)
                if b == nil || c < b!.0 { b = (c, [Array(w[from..<k])] + r.1) }
            }
            return b
        }
        for n in 1...max(1, s.lines) where n <= w.count { if let r = best(0, n) { return r.1 } }
        return nil
    }

    public static func srt(_ blocks: [CaptionBlock]) -> String {
        func t(_ s: Double) -> String { let ms = Int((max(0, s) * 1000).rounded()); return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, ms / 60000 % 60, ms / 1000 % 60, ms % 1000) }
        return blocks.enumerated().map { "\($0.offset + 1)\n\(t($0.element.start)) --> \(t($0.element.end))\n\($0.element.text)\n" }.joined(separator: "\n")
    }
}
