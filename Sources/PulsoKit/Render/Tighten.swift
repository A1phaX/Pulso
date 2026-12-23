import Foundation

/// Shortens long stretches without speech, the way an editor jump-cuts through a race: the viewer keeps seeing the action,
/// in short looks, and everything that matters stays whole.
public enum Tighten {
    /// Shorter pauses than this are left alone.
    static let pause = 6.0
    static let fillers: Set<String> = ["um", "umm", "uh", "uhh", "uhm", "erm", "er", "mhm"]
    /// Small words people say twice while thinking. "Very very" and "no no" are meant.
    static let stutters: Set<String> = ["i", "the", "a", "an", "and", "to", "we", "you", "it", "that", "is", "but", "so", "in", "of", "this", "my", "he", "she", "they", "if", "was", "it's", "i'm"]
    /// Short pauses, "um" and words said twice. A little air stays around every word, or the speech sounds chopped.
    public static func short(start: Double, end: Double, words: [Word], keep: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        let w = words.filter { $0.end > start && $0.start < end }.sorted { $0.start < $1.start }; guard w.count > 1 else { return [] }
        var gone = Set<Int>()
        for i in w.indices { if fillers.contains(w[i].bare) { gone.insert(i) } else if i + 1 < w.count, stutters.contains(w[i].bare), w[i].bare == w[i + 1].bare, w[i + 1].start - w[i].end < 0.7, !(w[i].text.last.map { ".?!".contains($0) } ?? false) { gone.insert(i) } }
        let left = w.indices.filter { !gone.contains($0) }; var out: [ClosedRange<Double>] = []
        for (i, j) in zip(left, left.dropFirst()) {
            let stop = w[i].text.last.map { ".?!".contains($0) } ?? false, after = stop ? 0.22 : 0.1, before = 0.12
            let a = w[i].end + after, b = w[j].start - before, removes = j > i + 1
            guard b - a > (removes ? 0.08 : 0.3), !keep.contains(where: { $0.lowerBound < b && $0.upperBound > a }) else { continue }
            out.append(a...b)
        }
        return out
    }
    /// Two lists of cuts as one, in order and without overlaps.
    static func joined(_ a: [ClosedRange<Double>], _ b: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
        (a + b).sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { o, r in if let l = o.last, r.lowerBound <= l.upperBound + 0.1 { o[o.count - 1] = l.lowerBound...max(l.upperBound, r.upperBound) } else { o.append(r) } }
    }
    static let cut = 4.0, look = 2.0, least = 1.2

    /// The parts to leave out, in source time and in order. `keep` holds what must stay, such as results on screen and reactions.
    public static func cuts(start: Double, end: Double, words: [Word], keep: [ClosedRange<Double>], opening: Double) -> [ClosedRange<Double>] {
        var gaps: [(Double, Double)] = [], at = start + opening
        for w in words.sorted(by: { $0.start < $1.start }) where w.end > start && w.start < end {
            if w.start - at >= pause { gaps.append((at, w.start - 2.5)) } // the run-up to what is said next
            at = max(at, w.end + 2) // and how the last words land
        }
        if end - at >= pause { gaps.append((at, end - 2.5)) }
        var out: [ClosedRange<Double>] = []
        for g in gaps {
            var free = [(g.0, g.1)]
            for k in keep { free = free.flatMap { a, b in k.upperBound <= a || k.lowerBound >= b ? [(a, b)] : [(a, k.lowerBound), (k.upperBound, b)] } }
            for (a, b) in free where b - a >= least {
                var t = a
                while b - t >= least { let stop = min(b, t + cut); out.append(t...(b - stop < look + least ? min(b, stop) : stop)); t = stop + look }
            }
        }
        return out
    }
}
