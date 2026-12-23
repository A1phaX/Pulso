import Foundation

/// Clips from an interview: a question, and its whole answer. The parts are found from how the conversation is built, which holds for
/// the whole recording at once, and only the best of them are read closely.
extension Highlighter {
    /// The least a passage needs to become a clip. Better three that work than twelve that confuse.
    static let context = 0.85, worth = 0.655

    /// Nil when the recording is not a conversation of questions and answers, so the usual search takes over.
    func interview(_ s: [Sentence], _ sig: Signals, line: Timeline, walls: [ClosedRange<Double>], duration: Double, recording: String, model: any LanguageModel, found: (@Sendable (Candidate) async -> Void)? = nil, progress: (@Sendable (Double) -> Void)? = nil) async throws -> [Candidate]? {
        doing?("Finding questions and answers", 0.1)
        let p = Passages(s, walls: walls), topics = Topics(s)
        let all = p.exchanges(self, least: max(14, min(20, preferences.minimum)), most: max(40, min(80, preferences.maximum)), target: min(50, max(25, preferences.target * 0.8)), count: preferences.count * 5) { [doing] f in doing?("Finding questions and answers", 0.1 + f * 0.3) }
        log("interview: \(all.count) questions with an answer, \(all.filter { $0.context >= Self.context && $0.worth >= Self.worth }.count) strong enough")
        guard all.count >= 4 else { return nil }
        doing?("Checking that each clip makes sense on its own", 0.4)
        var out: [Candidate] = [], turned = 0
        for x in all where out.count < preferences.count {
            try Task.checkCancellation()
            guard x.context >= Self.context, x.worth >= Self.worth else { turned += 1; continue }
            var c = candidate(x, p, s, sig, line, duration: duration)
            if preferences.avoid.contains(c.category) { continue }
            // The same thing asked twice makes one clip.
            if out.contains(where: { Self.similarity($0.excerpt, c.excerpt) > 0.4 || topics.likeness($0, c) > 0.72 }) { continue }
            // A last look by the model: nothing that sells something gets through, whatever words it uses.
            if try await model.promotes(c.excerpt) { log("interview: \(c.id) reads like an advertisement and is left out"); turned += 1; continue }
            do {
                var told = try await model.story(in: line.text(c.start, c.end), facts: line.facts(c.start, c.end).lines, recording: recording)
                for k in [\Story.who, \.setup, \.event, \.ending, \.cause, \.appeal] { told[keyPath: k] = MetadataWriter.naming(told[keyPath: k], line.hero) }
                if told.event.isEmpty { told.event = c.story?.event ?? "" }; if told.kind == .nothing { told.kind = .story }; told.clear = 2; c.story = told
                c.explanation = Self.explanation(told, c.scores, concerns: c.concerns, fallback: c.reasons)
            } catch let e where e is CancellationError || e is ModelAway { throw e } catch { log("interview: \(c.id) told in its own words: \(error.localizedDescription)") }
            log("interview: \(clock(c.start)) worth \(Int(x.worth * 100)) context \(Int(x.context * 100)) pull \(Int(x.opening.pull * 100)) \(c.excerpt.prefix(90))")
            out.append(c); await found?(c); progress?(0.4 + 0.6 * Double(out.count) / Double(preferences.count))
        }
        return out.sorted { $0.scores.overall > $1.scores.overall }
    }

    func candidate(_ x: Passages.Passage, _ p: Passages, _ s: [Sentence], _ sig: Signals, _ line: Timeline, duration: Double) -> Candidate {
        let r = x.range, first = s[r.lowerBound].words[min(x.opening.skip, s[r.lowerBound].words.count - 1)]
        var (a, b) = cutPoints(r, s, sig, duration: duration)
        if x.opening.skip > 0 { a = max(0, first.start - 0.04) }
        // Someone thinking aloud before the first word: the recogniser stretches the word over the pause.
        if first.end - first.start > 1.2 { a = max(a, first.end - 0.6) }
        if let w = p.walls.first(where: { $0.lowerBound >= a && $0.lowerBound < b }) { b = min(b, w.lowerBound - 0.02) }
        if let w = p.walls.last(where: { $0.upperBound > a && $0.lowerBound < a }) { a = max(a, w.upperBound + 0.02) }
        var (sc, why, bad) = score(r, s, sig, nil, line: line, focus: .conversation)
        func pct(_ v: Double) -> Double { min(100, max(0, v * 100)) }
        sc.context = pct(x.context); sc.standalone = pct(x.context); sc.clarity = pct(x.context * 0.95); sc.hook = pct(0.35 + x.opening.pull * 0.6)
        sc.payoff = pct(0.35 + x.ending * 0.6); sc.coherence = pct(0.4 + x.ending * 0.25 + x.context * 0.3); sc.engagement = pct(x.worth); sc.insight = pct(x.worth * 0.95); sc.shareability = pct(x.worth * 0.9)
        why = ["Opens on a question and gives the whole answer"] + why.filter { $0 != "Opens with a question" }; bad = x.concerns
        let said = [s[r.lowerBound].words.dropFirst(x.opening.skip).map(\.text).joined(separator: " ")] + s[r].dropFirst().map(\.text)
        let text = said.joined(separator: " ")
        var story = Story(who: line.hero ?? "", setup: x.question.map { s[$0].text } ?? "", event: x.answer.map { s[$0].prefix(3).map(\.text).joined(separator: " ") } ?? "", ending: s[r.upperBound].text, appeal: "")
        story.kind = .story; story.clear = 2
        var c = Candidate(id: String(format: "%06d-%06d", Int(a * 10), Int(b * 10)), start: a, end: b, category: .interesting, scores: sc, reasons: why, concerns: bad, story: story, part: nil, explanation: why[0] + ".", excerpt: text, proposedBy: "interview", metadata: ClipMetadata())
        // Several questions in a row are usually one question asked again, and the first says it best: "What would you regret not doing? If no, why not?"
        c.asks = x.question.flatMap { q in s[min(r.lowerBound, q)...q].lazy.compactMap { MetadataWriter.question($0.text) }.first } // A question quoted later in the answer is never what the clip is about.
        return c
    }
}

extension MetadataWriter {
    /// The question over an interview clip: as it was asked, or, where that needs the talk before it, as the passage answers it.
    static func asking(_ c: Candidate, _ model: any LanguageModel, used: [String]) async throws -> String? {
        guard c.proposedBy == "interview" else { return nil }
        if let q = c.asks.flatMap(question), !used.contains(q) { return q }
        let said: String?
        do { said = try await model.asked(c.excerpt) } catch let e where e is CancellationError || e is ModelAway { throw e } catch { return nil }
        guard let said, let q = question(said), !used.contains(q) else { log("title: no question for \(c.id) from \(said ?? "nothing")"); return nil }
        // Only about what is really said, and never "What does the speaker think?"
        func stem(_ w: String) -> String { w.count > 5 ? String(w.prefix(5)) : w }
        let own = Set(Timeline.words(c.excerpt).map(stem)), about = content(q).map(stem)
        guard !about.isEmpty, Double(about.filter { w in own.contains(w) || w.count >= 4 && own.contains { $0.count >= 4 && ($0.hasPrefix(w) || w.hasPrefix($0)) } }.count) / Double(about.count) >= 0.5, q.range(of: #"\b(speaker|guest|host|(?<!this )interview\w*|passage|part|person)\b"#, options: [.regularExpression, .caseInsensitive]) == nil else { log("title: \(q) is not what \(c.id) says"); return nil }
        return q
    }
    /// "The Speaker" and "A Woman" are how a report talks. A question is put to the guest instead, and any other title goes before a report.
    static func addressed(_ titles: [String]) -> [String] {
        let who = #"\b(the (speaker|guest|interviewee|host|interviewer)|an? (man|woman|person|speaker|guest)|someone)\b"#
        let all = titles.map { t in t.hasSuffix("?") ? t.replacingOccurrences(of: #"\bthe (speaker|guest|interviewee)\b"#, with: "You", options: [.regularExpression, .caseInsensitive]) : t }
        let vague = { (t: String) in t.range(of: who, options: [.regularExpression, .caseInsensitive]) != nil }
        return all.filter { !vague($0) } + all.filter(vague)
    }
    /// A spoken question as a title: the question itself, without what leads up to it. Nil when too little or too much is left.
    static func question(_ said: String) -> String? {
        guard said.contains("?") else { return nil }
        var w = said.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: #"\b(what|who|how|where|why)'s\b"#, with: "$1 is", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\bthe (speaker|guest|interviewee)'s\b"#, with: "your", options: [.regularExpression, .caseInsensitive]).split(separator: " ").map(String.init)
        if let q = w.lastIndex(where: { $0.contains("?") }) { w = Array(w[...q]) }
        func bare(_ i: Int) -> String { w[i].lowercased().trimmingCharacters(in: .punctuationCharacters) }
        let asks: Set<String> = ["what", "why", "how", "who", "where", "when", "which"], helps: Set<String> = ["do", "does", "did", "is", "are", "was", "were", "can", "could", "should", "would", "will", "have", "has", "if"]
        // The question proper starts at its question word, after the last "I guess the question is,".
        var from = 0
        for i in w.indices where i == 0 || w[i - 1].last.map({ ",.:;—".contains($0) }) == true || ["is", "so", "and", "then", "but", "well", "say"].contains(bare(i - 1)) {
            if w.count - i >= 4, asks.contains(bare(i)) || helps.contains(bare(i)) && (i == 0 || w[i - 1].hasSuffix(",") || bare(i - 1) == "so" || bare(i - 1) == "and") { if from == 0 || w.count - i >= 6 { from = i } }
        }
        while from < w.count - 4, Passages.joiners.contains(bare(from)) { from += 1 }
        var t = w[from...].joined(separator: " ").trimmingCharacters(in: .whitespaces)
        for (p, r) in [(#"\b(that|this|these|those) (?=(fear|anger|pain|problem|feeling|goal|journey|habit|pattern)s?\b)"#, ""), (#"\bdo you think (?!you\b|i\b|we\b|it\b)"#, ""), (#"\b(would you say|you know(?=,)|sort of|kind of|like|i guess|actually|exactly|at this moment in time|right now),? "#, ""), (#"\b1st\b"#, "first"), (#"\s+"#, " ")] { t = t.replacingOccurrences(of: p, with: r, options: [.regularExpression, .caseInsensitive]) }
        // "Why so many young men are struggling?" needs its helping word back.
        t = t.replacingOccurrences(of: #"^what is it that (?:you (?:see|hear|think) )?people (\w+)"#, with: "What do people $1", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"^what (?:do )?people (\w+ing)\b"#, with: "What are people $1", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"^why so many (.+?) are "#, with: "Why are so many $1 ", options: [.regularExpression, .caseInsensitive])
        // "Why is it so important right now?" says nothing on its own. The part before it may.
        let open = #"\b(it|this(?! (interview|podcast|show)\b)|these|those|him|her|them|he|she|they)\b|\bthat\?$|\bthat (impact|person|fear|one)\b"#
        if t.range(of: open, options: [.regularExpression, .caseInsensitive]) != nil {
            let whole = w.joined(separator: " "); guard let cut = whole.range(of: #",? (and|then) (why|how|what|who|does|do|is)\b"#, options: [.regularExpression, .caseInsensitive]), cut.lowerBound > whole.startIndex else { return nil }
            let front = String(whole[..<cut.lowerBound]) + "?"; return front.count < whole.count ? question(front) : nil
        }
        let n = t.split(separator: " ").count
        guard (4...12).contains(n), t.count <= 72 else { return nil }
        // "How, based on your experience there?" and "What, 17 years old?" broke off before they asked anything.
        guard t.range(of: #"^\w+,|^if\b|\b(why|how) not\?$|\bthere\?$"#, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        let first = t.split(separator: " ")[0].lowercased().trimmingCharacters(in: .punctuationCharacters)
        guard asks.contains(first) || helps.contains(first), t.range(of: #"^(do|did) you know\b|^do what\b|^(would|could|should|will|can|do|does|did) (happen|be|have|mean|what|to|not)\b|^how long you\b|^(what|why|how) (i|you|we|they) \w+"#, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        // "What Would Your Answer Be?" could stand over any clip.
        let empty: Set<String> = ["doing", "answer", "question", "message", "advice", "thing", "things", "way", "like", "mean", "say", "said", "do", "does", "did", "see", "think", "feel", "would", "could", "should", "have", "has", "make", "get", "go", "know", "right", "now", "really", "typical", "day", "one", "then", "point", "example", "part", "step", "steps", "name", "some", "build", "going", "start", "first", "similarity", "find", "want", "need", "talk", "tell", "work", "happen", "happens"]
        guard content(t).contains(where: { !empty.contains($0) }) || t.lowercased().contains(" you care ") || t.lowercased().hasPrefix("how are you really") else { return nil }
        return headline(t.hasSuffix("?") ? t : t + "?")
    }
}
