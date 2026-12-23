import Foundation

/// Quran recitation. The words are not transcribed, because a wrong word in a verse is worse than no captions,
/// so clips are found from the reciter's own pauses. Nothing inside a clip is cut, covered or added to.
public enum Recitation {
    private static let sure: Set<String> = ["recitation", "recitations", "recited", "recites", "reciting", "reciter", "tilawah", "tilawat", "tilawa", "qari", "qirat", "qiraat", "taraweeh", "تلاوة", "تلاوات", "القارئ", "ترتيل", "تجويد"]
    private static let chapter: Set<String> = ["surah", "sura", "surat", "suratul", "سورة", "سوره"]
    /// Someone explaining a chapter is a talk, not a recitation.
    private static let about: Set<String> = ["tafsir", "tafseer", "explained", "explanation", "explaining", "lecture", "lesson", "meaning", "story", "stories", "talk", "podcast", "learn", "reaction", "تفسير", "شرح"]
    private static let subject: Set<String> = ["quran", "koran", "qur", "surah", "sura", "surat", "islam", "islamic", "القرآن", "قرآن"]

    public static func applies(_ title: String, _ f: ContentFocus) -> Bool { f == .recitation || f == .automatic && names(title) }
    public static func names(_ title: String) -> Bool {
        let w = Set(Timeline.words(title).map { $0.precomposedStringWithCanonicalMapping }); guard w.isDisjoint(with: about) else { return false }
        if !w.isDisjoint(with: chapter) { return true }
        // "Poem recitation" is something else. Arabic words for reciting need nothing beside them.
        let hits = w.intersection(sure); return hits.contains { $0.unicodeScalars.contains { $0.value > 0x5FF } || ["tilawah", "tilawat", "tilawa", "qari", "qirat", "qiraat", "taraweeh"].contains($0) } || (!hits.isEmpty && !w.isDisjoint(with: subject))
    }

    struct Pause: Equatable { var start: Double, end: Double; var length: Double { end - start }; var middle: Double { (start + end) / 2 } }
    /// Quiet stretches between phrases, measured against this recording. An echoing room never becomes silent.
    static func pauses(_ s: Signals, shortest: Double = 0.5) -> [Pause] {
        guard s.loudness.count > 20 else { return [] }
        let line = max(s.noiseFloor + (s.median - s.noiseFloor) * 0.35, s.median - 22)
        var out: [Pause] = [], from: Int?
        for (i, l) in s.loudness.enumerated() {
            if Double(l) < line { from = from ?? i } else if let f = from { let p = Pause(start: Double(f) * Signals.step, end: Double(i) * Signals.step); if p.length >= shortest { out.append(p) }; from = nil }
        }
        if let f = from { out.append(Pause(start: Double(f) * Signals.step, end: Double(s.loudness.count) * Signals.step)) }
        return out
    }

    static func find(_ s: Signals, duration: Double, title: String, _ p: HighlightPreferences) -> Highlighter.Outcome {
        let all = pauses(s), most = p.automatic ? HighlightPreferences.most(duration) : p.count
        var edges = all; if edges.first.map({ $0.start > 1 }) ?? true { edges.insert(Pause(start: 0, end: 0), at: 0) }
        if edges.last.map({ $0.end < duration - 1 }) ?? true { edges.append(Pause(start: duration, end: duration)) }
        let typical = max(0.6, all.map(\.length).sorted().dropFirst(all.count / 2).first ?? 0.6)
        var pool: [(a: Double, b: Double, score: Double, first: Pause, last: Pause)] = []
        for i in edges.indices { for j in edges.indices[(i + 1)...] {
            // Half a second of quiet stays at each end, so no first or last sound is touched.
            let a = max(edges[i].middle, edges[i].end - 0.5), b = min(edges[j].middle, edges[j].start + 0.7), long = b - a
            if long > p.flexMaximum { break }; guard long >= p.flexMinimum else { continue }
            // A longer pause is more likely to be the end of a verse than a breath is.
            func rest(_ x: Pause) -> Double { min(1, x.length / (typical * 2)) }
            pool.append((a, b, 45 + 20 * rest(edges[i]) + 25 * rest(edges[j]) - 15 * min(1, abs(long - p.target) / p.target), edges[i], edges[j]))
        } }
        var chosen: [(a: Double, b: Double, score: Double, first: Pause, last: Pause)] = []
        for x in pool.sorted(by: { $0.score > $1.score }) where chosen.count < most && !chosen.contains(where: { $0.a < x.b && $0.b > x.a }) { chosen.append(x) }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let made = chosen.map { x -> Candidate in
            var m = ClipMetadata(); m.titles = [name]; m.description = name; m.hashtags = ["#quran", "#recitation"]
            var sc = Scores(); sc.coherence = x.score; sc.pacing = x.score; sc.audio = x.score; sc.standalone = x.score; sc.lens = .conversation
            return Candidate(id: String(format: "%06d-%06d", Int(x.a * 10), Int(x.b * 10)), start: x.a, end: x.b, category: .emotional, scores: sc,
                             reasons: [String(format: "It begins after a pause of %.1f seconds and ends in one of %.1f seconds", x.first.length, x.last.length), "Nothing inside it is cut"],
                             concerns: ["PULSO does not know where a verse ends. Listen to the beginning and the end before you post it"],
                             explanation: "One unbroken passage between two pauses of the reciter.", excerpt: "", proposedBy: "pauses", metadata: m)
        }
        var notes = ["Treated as a recitation. PULSO does not write down the words, so there are no captions, and it adds no music, effects or cuts. If this is a talk, choose \u{201C}Talk or podcast\u{201D} and find clips again."]
        if made.isEmpty { notes.append("No passage of a fitting length lies between two clear pauses. Try a longer target length.") }
        return Highlighter.Outcome(candidates: made, notes: notes, focus: .recitation, genre: Genre(.faith))
    }
}
