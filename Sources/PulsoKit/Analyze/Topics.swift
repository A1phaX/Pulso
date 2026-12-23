import Foundation
import NaturalLanguage

/// A named part of a recording, as its maker marked it.
public struct Chapter: Codable, Hashable, Sendable {
    public var title: String, start: Double, end: Double
    public init(title: String, start: Double, end: Double) { self.title = title; self.start = start; self.end = end }
    public var isAdvert: Bool { let w = Timeline.words(title); return !Set(w).isDisjoint(with: ["ad", "ads", "advert", "adverts", "advertisement", "sponsor", "sponsors", "sponsored", "sponsorship"]) }
    /// Long videos often open with their best lines cut together. Those come back later in full.
    public var isTeaser: Bool { let w = Timeline.words(title); return w.count <= 3 && !Set(w).isDisjoint(with: ["intro", "introduction", "teaser", "trailer", "preview", "highlights"]) }
}

/// What parts of a conversation are about, and how much two of them have in common.
final class Topics: @unchecked Sendable {
    private let lock = NSLock(), embedding = NLEmbedding.sentenceEmbedding(for: .english)
    private var seen: [String: (words: [String: Double], meaning: [Double]?)] = [:]
    /// Words that turn up all through the recording say little about any one part of it.
    private var common: [String: Double] = [:]

    init(_ s: [Sentence]) {
        var parts: [Set<String>] = [], now = Set<String>(), from = s.first?.start ?? 0
        for x in s { now.formUnion(Self.terms(x.text)); if x.end - from > 60 { parts.append(now); now = []; from = x.end } }
        if !now.isEmpty { parts.append(now) }
        for p in parts { for w in p { common[w, default: 0] += 1 } }
        for (w, n) in common { common[w] = log(1 + Double(parts.count) / n) }
    }
    static func terms(_ t: String) -> [String] {
        let g = NLTagger(tagSchemes: [.lexicalClass, .lemma]); g.string = t; var out: [String] = []
        g.enumerateTags(in: t.startIndex..<t.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitPunctuation, .omitWhitespace]) { tag, r in
            if let tag, [.noun, .adjective, .verb, .personalName, .placeName, .organizationName].contains(tag) {
                let w = (g.tag(at: r.lowerBound, unit: .word, scheme: .lemma).0?.rawValue ?? String(t[r])).lowercased()
                if w.count > 2, !MetadataWriter.common.contains(w), !["thing", "people", "something", "someone", "know", "think", "want", "feel", "make", "go", "get", "say", "tell", "way", "time", "lot", "mean", "really", "right", "good", "have", "do", "be"].contains(w) { out.append(w) }
            }
            return true
        }
        return out
    }
    private func read(_ c: Candidate) -> (words: [String: Double], meaning: [Double]?) {
        let key = c.id + (c.story?.event ?? "")
        if let s = lock.withLock({ seen[key] }) { return s }
        var w: [String: Double] = [:]; for t in Self.terms(c.excerpt) { w[t, default: 0] += common[t] ?? 1 }
        let v = c.story.flatMap { s in s.isEmpty ? nil : embedding?.vector(for: s.event) }
        lock.withLock { seen[key] = (w, v) }; return (w, v)
    }
    /// 0 for unrelated, 1 for the same subject.
    func likeness(_ a: Candidate, _ b: Candidate) -> Double {
        let x = read(a), y = read(b)
        func norm(_ v: some Sequence<Double>) -> Double { max(1e-9, v.reduce(0) { $0 + $1 * $1 }.squareRoot()) }
        let words = x.words.reduce(0) { $0 + $1.value * (y.words[$1.key] ?? 0) } / norm(x.words.values) / norm(y.words.values)
        guard let p = x.meaning, let q = y.meaning, p.count == q.count else { return words }
        return words * 0.6 + max(0, zip(p, q).reduce(0) { $0 + $1.0 * $1.1 } / norm(p) / norm(q)) * 0.4
    }

    /// Where an opening made of later moments ends. Nil when the recording simply begins.
    static func teaserEnd(_ s: [Sentence], duration: Double) -> Double? {
        guard duration > 1200 else { return nil }
        func grams(_ t: String) -> Set<String> { let w = Timeline.words(t); return w.count < 5 ? [] : Set((0...(w.count - 5)).map { w[$0..<($0 + 5)].joined(separator: " ") }) }
        let later = s.filter { $0.start > 240 }.reduce(into: Set<String>()) { $0.formUnion(grams($1.text)) }
        let early = s.filter { $0.start < 240 }, again = early.filter { let g = grams($0.text); return g.count >= 2 && Double(g.intersection(later).count) >= Double(g.count) * 0.5 }
        return again.count >= 3 ? again.last!.end : nil
    }
}
