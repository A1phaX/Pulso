import Foundation
import NaturalLanguage

/// Finds the parts of a conversation that stand on their own, from how the conversation is built: who asks, who answers,
/// where a thought begins and where it lands. A clip made from such a part starts at its real beginning and stops at its real end,
/// instead of being stretched around an interesting sentence.
final class Passages: @unchecked Sendable {
    struct Opening: Sendable { var line: Int; /// Words in front that only join it to what came before, such as "So" and "And yeah".
        var skip = 0; /// How well a stranger can follow it, 0 to 1.
        var clear: Double; /// How much it makes someone want to hear the next sentence, 0 to 1.
        var pull: Double; var asks = false; var missing: [String] = [] }
    struct Passage: Sendable { var range: ClosedRange<Int>; var opening: Opening; var ending: Double; var worth: Double; /// 0 to 1: how sure it is that a stranger can follow the whole of it.
        var context: Double; var concerns: [String] = []; /// The answer and the line that asks, where the passage is a question with its answer.
        var answer: ClosedRange<Int>?, question: Int? }

    let s: [Sentence]
    /// Who says each line. Nil when the voices were not told apart.
    let who: [Int?]
    /// Lines no clip may touch.
    let walls: [ClosedRange<Double>]
    private let barred: [Bool]
    init(_ s: [Sentence], walls: [ClosedRange<Double>] = []) {
        self.s = s; self.walls = walls
        who = s.map { x in var n: [Int: Int] = [:]; for w in x.words { if let v = w.voice { n[v, default: 0] += 1 } }; return n.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key }
        barred = s.map { x in walls.contains { min($0.upperBound, x.end) - max($0.lowerBound, x.start) > 0.2 } }
    }
    func blocked(_ i: Int) -> Bool { barred[i] }
    /// Whether somebody else starts speaking at this line.
    func turns(at i: Int) -> Bool { i > 0 && (who[i] != nil && who[i - 1] != nil ? who[i] != who[i - 1] : false) }

    // MARK: Openings

    static let joiners: Set<String> = ["so", "and", "but", "well", "um", "uh", "okay", "ok", "yeah", "yes", "right", "now", "like", "oh", "ah", "hmm", "mm", "anyway", "because", "or", "then", "also", "plus", "no"]
    /// Said when answering or agreeing. What it answers has not been heard.
    static let replies: Set<String> = ["yes", "yeah", "no", "exactly", "absolutely", "correct", "right", "sure", "true", "totally", "definitely", "nope", "yep", "indeed", "precisely", "same"]
    private static let backward = #"\b(as (i|we|you) (said|mentioned|discussed|talked|explained)|like (i|you|we) (said|mentioned)|(i|we|you)('ve| have)? (just |already |previously |earlier )?(said|mentioned|talked about|discussed|described|spoke about)( it| that| this)?( earlier| before| there| just now)|(i|we|you) (just |already )?(mentioned|talked about|discussed|described)|you were saying|i was saying|that'?s (exactly )?(why|what|how|where|when|it|right|the)|this is (why|what|how|where|exactly)|which (is|was|means)|the (other|same|former|latter|second|2nd|third|3rd|next|last|first|1st) (one|thing|part|point|reason|step|of (those|these|them))|(those|these|all) (things|two|three|four|five|2|3|4|5)|the opposite|in (that|this) (case|sense|way|moment|example)|if so|that person|what do you mean|another (one|thing|example|part|point)|for that (reason|matter)|by that|on (that|this) (point|note|subject|topic)|going back|back to|speaking of|(for|as an) example|for instance|it'?s (also )?(the same|that|like that)|same (thing|here|way)|instead of that|the reason (is|being)|the point is|even (for|then|so)|such a)\b"#
    private static let strong: [(String, Double)] = [
        (#"\b(why|how come)\b.*\?"#, 0.34), (#"\b(what|how|who|when|where|which)\b.*\?"#, 0.28), (#"\?"#, 0.16),
        (#"\b(most people|everyone|everybody|nobody|no one|we all|people always|people think|you think|we think)\b"#, 0.16), (#"\b(never|always|worst|biggest|hardest|single|only thing|number one|no\. ?1|most (important|dangerous|common|powerful))\b"#, 0.12),
        (#"\b(wrong|mistake|lie|lied|myth|secret|truth|problem|afraid|fear|ashamed|regret|broke|failed|fail|died|death|dying|kill|killed|lost|losing|cried|crying|pain|suffer\w*|trauma|addict\w*|divorce\w*|cancer|bankrupt|fired|quit|abuse\w*|lonel\w*|depress\w*|anxi\w*|anger|angry|shame)\b"#, 0.18),
        (#"\b(if you|when you|you're|your|you have to|you need to|you should|stop|imagine|picture this)\b"#, 0.12), (#"\b(when i was|i was \d+|years? ago|one day|i remember|the first time|i used to|i almost|i nearly|my (father|mother|dad|mom|mum|son|daughter|wife|husband|brother|sister|partner|friend))\b"#, 0.2),
        (#"(\$ ?\d|\b\d+ ?%|\b(million|billion|thousand|percent)\b)"#, 0.14), (#"\b(isn'?t|aren'?t|not|don'?t|doesn'?t|can'?t|won'?t)\b.*\b(it'?s|but|because|instead)\b"#, 0.12), (#"\b(love|hate|sex|money|rich|poor|power|success|happy|happiness|free|freedom|brain|body|god|enemy|war)\b"#, 0.1), (#"\b(actually|really is|turns out|in reality|the reality)\b"#, 0.06),
    ]
    private static let empty = #"\b(hello|welcome|thank you|thanks|nice to|good to (see|have)|let me (show|see|just|try|think)|let'?s (do|go|see|try)|can i|could you (pass|hold|show)|do you (mind|want to)|(is|was) that (right|okay|ok|correct|fair)|does that make sense|you know what i mean|what do you mean|i (don'?t|do not) know|are you (ready|okay)|shall we|(do )?you know what|guess what|what (is|was) the question)\b"#

    private let tagger = NLTagger(tagSchemes: [.lexicalClass])
    private let lock = NSLock(); private var known: [Int: Opening] = [:], nearness: [Int: [String: Double]] = [:]
    /// Pointing words in the first part of a line that nothing in the line itself explains.
    private func unresolved(_ text: String) -> [String] { lock.withLock {
        tagger.string = text; var tags: [(String, NLTag)] = []
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitPunctuation, .omitWhitespace]) { t, r in tags.append((text[r].lowercased().replacingOccurrences(of: "\u{2019}", with: "'"), t ?? .other)); return true }
        var out: [String] = [], thing = false, person = false
        for (k, x) in tags.enumerated() {
            if [.noun, .personalName, .organizationName, .placeName].contains(x.1) { thing = true; if x.1 == .personalName || Self.persons.contains(x.0) { person = true } }
            if ["somebody", "someone", "anybody", "anyone", "everybody", "everyone", "nobody", "people", "person"].contains(x.0) { person = true; thing = true }
            guard k < 14 else { continue }
            let next = k + 1 < tags.count ? tags[k + 1] : nil, last = k > 0 ? tags[k - 1] : nil
            switch x.0 {
            case "he", "she", "him", "her", "his", "hers": if !person { out.append(x.0) }
            case "they", "them", "their", "theirs": if !thing { out.append(x.0) }
            case "it", "its":
                // "It takes ten years to..." and "it's easy to..." point forward.
                let rest = tags.dropFirst(k + 1).prefix(7).map(\.0)
                if !thing, !(rest.contains("to") || rest.contains("that") || rest.contains("when") || rest.contains("if") || rest.contains("how")) { out.append(x.0) }
            case "this", "these", "those":
                if ["podcast", "show", "conversation", "world", "planet", "moment", "life", "country", "year", "week"].contains(next?.0 ?? "") { continue }
                if x.0 == "those", ["who", "people"].contains(next?.0 ?? "") { continue }
                if next?.1 == .noun || next?.1 == .adjective { if !thing || k < 5 { out.append(x.0 + " " + next!.0) } } else if !thing || k < 4 { out.append(x.0) }
            case "that" where next?.1 == .noun && !thing && k < 6: out.append("that " + next!.0)
            case "that":
                // After a verb or a noun it joins two parts. In front of a noun or at the start it points at something.
                if k == 0 || (["is", "was", "of", "about", "with", "like", "from", "for", "in", "on", "at", "to", "do", "does", "did", "let", "break", "know"].contains(last?.0 ?? "") || last?.1 == .verb && next?.1 == .noun && k + 2 >= tags.count) && (next == nil || next!.1 == .noun || next!.1 == .verb && k + 2 >= tags.count || next!.1 == .adjective || next!.1 == .conjunction || next!.1 == .preposition) { out.append("that" + (next?.1 == .noun ? " " + next!.0 : "")) }
            case "there" where next == nil || next?.1 == .conjunction: if !thing { out.append("there") }
            default: break
            }
        }
        return out
    } }
    static let persons: Set<String> = ["man", "woman", "guy", "girl", "boy", "father", "mother", "dad", "mom", "mum", "son", "daughter", "wife", "husband", "brother", "sister", "partner", "friend", "boss", "teacher", "master", "kid", "child", "baby", "doctor", "client", "student", "guest", "parents", "couple"]

    func opening(_ i: Int) -> Opening {
        if let k = lock.withLock({ known[i] }) { return k }
        let o = read(i); lock.withLock { known[i] = o }; return o
    }
    private func read(_ i: Int) -> Opening {
        let x = s[i]; var skip = 0; let bare = x.words.map(\.bare)
        while skip < bare.count - 4, skip < 5, Self.joiners.contains(bare[skip]) || bare[skip].isEmpty || skip + 1 < bare.count && bare[skip] == "you" && bare[skip + 1] == "know" && skip > 0 { skip += bare[skip] == "you" ? 2 : 1 }
        // "Now for" and "right now" are not joiners, and a cut needs a hair of room to sound clean.
        let replied = Self.replies.contains(bare.first ?? "")
        let text = x.words.dropFirst(skip).map(\.text).joined(separator: " "), low = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'"), n = x.words.count - skip
        var o = Opening(line: i, skip: skip, clear: 1, pull: 0.3); o.asks = text.contains("?")
        guard n >= 4, x.isClear, !blocked(i) else { o.clear = 0; o.pull = 0; return o }
        if i > 0, !s[i - 1].isComplete, x.start - s[i - 1].end < 0.6 { o.clear = 0; o.missing.append("starts in the middle of a sentence"); return o }
        if i > 0, s[i - 1].isComplete, x.words[0].text.first(where: \.isLetter)?.isLowercase == true, x.start - s[i - 1].end < 0.4 { o.clear -= 0.25 }
        let lost = unresolved(text); if !lost.isEmpty { o.clear -= 0.3 + 0.15 * Double(min(3, lost.count) - 1); o.missing += lost.map { "\u{201C}\($0)\u{201D} is not explained" } }
        if let r = low.range(of: Self.backward, options: .regularExpression) { o.clear -= low.distance(from: low.startIndex, to: r.lowerBound) < 60 ? 0.45 : 0.25; o.missing.append("points back: \u{201C}\(low[r])\u{201D}") }
        // The answer to a question nobody has heard.
        if i > 0, s[i - 1].text.contains("?"), x.start - s[i - 1].end < 4, !o.asks || turns(at: i) { o.clear -= replied ? 0.6 : 0.3; o.missing.append("answers a question that is not in the clip") } else if replied { o.clear -= 0.4; o.missing.append("answers something that is not in the clip") }
        if skip > 0 { o.clear -= ["because", "or", "then", "also", "plus", "but"].contains(bare[0]) ? 0.18 : 0.06 }
        if low.range(of: Self.empty, options: .regularExpression) != nil { o.pull -= 0.25; o.clear -= 0.1 }
        // "You do exercise in the morning?" only asks for a nod.
        if o.asks, text.filter({ $0 == "?" }).count == 1 { let w = Set(low.split { !$0.isLetter }.map(String.init)); if w.isDisjoint(with: ["what", "why", "how", "who", "where", "when", "which"]), !["do", "does", "did", "is", "are", "was", "can", "could", "should", "would", "will", "have", "has", "if"].contains(x.words[skip].bare) || low.hasSuffix(", right?") || low.hasSuffix("correct?") { o.pull -= 0.3 } }
        if low.range(of: #"^what (is|are|was) (your|the|my|this|that), "#, options: .regularExpression) != nil { o.clear -= 0.45 }
        for (p, v) in Self.strong where low.range(of: p, options: .regularExpression) != nil { o.pull += v }
        if n > 30 { o.pull -= 0.15 } else if n >= 6, n <= 18 { o.pull += 0.08 }
        if MetadataWriter.content(text).count < 2 { o.pull -= 0.15; o.clear -= 0.15 }
        if !x.isComplete { o.clear -= 0.15 }
        o.clear = max(0, min(1, o.clear)); o.pull = max(0, min(1, o.pull)); return o
    }

    // MARK: Endings

    /// How well the thought is finished after line `j`, 0 to 1.
    func ending(_ j: Int, _ h: Highlighter) -> Double {
        guard !blocked(j) else { return 0 }
        let bare = s[j].words.map(\.bare), gap = j + 1 < s.count ? s[j + 1].start - s[j].end : 9
        // "What could I do about it? Nothing." A single word can be the whole point.
        if bare.count <= 3, s[j].isComplete, !s[j].text.contains("?"), let f = bare.first, !Highlighter.nods.contains(f), gap > 1, j > 0, s[max(0, j - 3)..<j].contains(where: { $0.text.contains("?") || $0.text.lowercased().contains("conclusion") }) { return j + 1 < s.count && s[j + 1].text == s[j].text ? 0.5 : 0.85 }
        if ["is", "are", "was", "were", "to", "the", "of", "and", "that", "with", "for", "mean", "means", "say", "example"].contains(bare.last ?? "") { return 0 }
        if ["give", "tell", "look", "take", "show"].contains(bare.first ?? "") { return 0 }
        var v = h.closing(j, s); guard v > 0 else { return 0 }
        // "This is one thing." closes nothing.
        if MetadataWriter.content(s[j].text).count < 2, bare.count <= 8 { v -= 0.35 }
        if j + 1 < s.count { if turns(at: j + 1) { v += 0.45 } else if who[j] != nil, s[j + 1].start - s[j].end < 0.35 { v -= 0.12 }; if blocked(j + 1) { v += 0.2 } }
        let l = Highlighter.plain(s[j].text)
        if Highlighter.pointsAhead(s[j].text) { v -= 0.5 }
        if l.range(of: #"^(and|but|so|because|or) (then|if|when|the|there)\b"#, options: .regularExpression) != nil { v -= 0.1 }
        if l.range(of: #"\b(thank you|thanks|you're welcome|nice to|goodbye|appreciate (it|you))\b"#, options: .regularExpression) != nil { v -= 0.8 }
        if l.range(of: #"\b(that's (why|what|how|when|the)|this is (why|how|what)|in the end|and that|the moment you|ultimately|so (you|we|it|that))\b"#, options: .regularExpression) != nil { v += 0.12 }
        return max(0, min(1.4, v)) / 1.4
    }

    // MARK: Whole passages

    /// Every part that could stand alone, best first, one for each stretch of the conversation.
    func find(_ h: Highlighter, topics: Topics, least: Double, most: Double, target: Double, count: Int) -> [Passage] {
        var all: [Passage] = []
        for i in s.indices {
            let o = opening(i); guard o.clear >= 0.62, o.pull >= 0.3 else { continue }
            var best: Passage?, j = i, said = 0
            while j < s.count, !blocked(j), s[j].end - s[i].start <= most {
                said += s[j].words.count
                if j > i, Highlighter.changesSubject(s[j]) { break }
                if j > i, s[j].start - s[j - 1].end > 6 { break }
                let long = s[j].end - s[i].start
                if long >= least, said >= 35 { let e = ending(j, h); if e >= 0.35, let p = whole(i...j, o, e, target), best == nil || p.worth > best!.worth { best = p } }
                j += 1
            }
            if let best { all.append(best) }
        }
        all.sort { $0.worth > $1.worth }
        var out: [Passage] = []
        for p in all where out.count < count { if !out.contains(where: { Highlighter.overlap(time($0.range), time(p.range)) > 0.25 }) { out.append(p) } }
        return out
    }
    static let greeting = #"^\W*(hi|hello|hey|welcome)\b[ ,]*(everyone|everybody|guys|friends|to (the|my|our|another)|back to|and welcome)|\bwelcome (back )?to (the|my|our|this|another) (show|podcast|channel|episode)"#
    /// "You know how to use an iPad, right?" asks for a nod, not for an answer.
    static func nodding(_ t: String) -> Bool {
        t.filter { $0 == "?" }.count == 1 && t.range(of: #",? (right|okay|ok|yeah|you know|correct|isn't it|you see)\?["”]?$"#, options: [.regularExpression, .caseInsensitive]) != nil
            && t.range(of: #"(^|[,.:] |\b(so|and|but) )(what|why|how|who|where|when|which|do|does|did|is|are|was|were|can|could|should|would|will|have|has)\b"#, options: [.regularExpression, .caseInsensitive]) == nil
    }
    /// Every question one person asks that another answers at some length. The clip starts on the question and stops where the answer is complete.
    func exchanges(_ h: Highlighter, least: Double, most: Double, target: Double, count: Int, progress: ((Double) -> Void)? = nil) -> [Passage] {
        let told = who.contains { $0 != nil }; var all: [Passage] = []
        for q in s.indices where s[q].text.contains("?") && !blocked(q) && !Self.nodding(s[q].text) {
            progress?(Double(q) / Double(s.count))
            // The answer begins where the other person takes over, a few lines on at most.
            var a = q + 1, own = 0
            if told { while a < s.count, who[a] == who[q] || who[a] == nil || s[a].words.count < 3, own < 4, s[a].start - s[q].end < 14 { a += 1; own += 1 } }
            guard a < s.count, !blocked(a), !told || who[a] != who[q], s[a].start - s[q].end < 14 else { continue }
            // Only the last question before the answer is the one being answered, unless the one before it says the same more clearly.
            let later = (q + 1..<max(q + 1, a)).filter { s[$0].text.contains("?") && s[$0].words.count >= 4 }.count
            guard later <= 1 else { continue }
            let mine = who[a]; var best: Passage?
            // The line before the question often names what it is about: "The thing that holds us back is fear. How do we overcome it?"
            for i in [q, q - 1, q - 2] where i >= 0 && !blocked(i) && (i == q || told && who[i] == who[q] && s[q].start - s[i].start < 11 && s[i].isComplete) {
                var o = opening(i); guard o.clear >= 0.6 else { continue }
                if i != q { let l = opening(q); o.pull = max(o.pull, l.pull) - 0.06 }
                o.asks = true; o.pull -= min(0.2, max(0, s[a].start - s[i].start - 9) * 0.02)
                var j = a, said = 0, asked = 0
                while j < s.count, !blocked(j), length(i...j) <= most {
                    if told, who[j] != nil, who[j] != mine { if s[j].words.count > 6 { break }; if s[j].text.contains("?") { asked += 1; if asked > 1 { break } } } else { said += s[j].words.count }
                    if !told, j > a, s[j].text.contains("?"), s[j].words.count > 5 { break }
                    if said >= 32, length(i...j) >= least, !told || who[j] == mine {
                        let e = ending(j, h); if e >= 0.3, var p = whole(i...j, o, e, target) {
                            p.answer = a...j; let v = answered(q, a...j); p.worth = p.worth * 0.72 + v * 0.28 - (told && who[q] == 0 ? 0.08 : 0); p.context = min(1, p.context + (v < 0.3 ? -0.12 : 0.03)); p.question = q
                            if best == nil || p.worth > best!.worth { best = p }
                        }
                    }
                    j += 1
                }
            }
            if let best { all.append(best) }
        }
        all.sort { $0.worth > $1.worth }
        var out: [Passage] = []
        for p in all where out.count < count { if !out.contains(where: { Highlighter.overlap(time($0.range), time(p.range)) > 0.15 }) { out.append(p) } }
        return out
    }
    /// How long a stretch lasts once its silences are cut, which is how people will see it.
    func length(_ r: ClosedRange<Int>) -> Double { s[r.upperBound].end - s[r.lowerBound].start - zip(r, r.dropFirst()).reduce(0) { $0 + max(0, s[$1.1].start - s[$1.0].end - 0.4) } }
    private static let meaning = NLEmbedding.sentenceEmbedding(for: .english)
    private static let pointing = #"\b(like this|like that|right here|over here|this one|look at (this|that|my|your)|you see (this|that|here)|hold (this|it)|your hand|my hand|come here|stand up|show you|touch you)\b"#
    /// How much of an answer the answer is: about the same thing, concrete, and something that can be followed without seeing the room. 0 to 1.
    func answered(_ q: Int, _ r: ClosedRange<Int>) -> Double {
        let text = s[r].map(\.text).joined(separator: " "), low = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'"), words = max(1, s[r].reduce(0) { $0 + $1.words.count })
        var v = 0.45
        // Only the start of the answer counts here, so every later ending of it gives the same result, and this is the slowest step.
        let start = String(low.prefix(400)), near = lock.withLock { () -> Double in
            if let d = nearness[q]?[start] { return d }
            let d = Self.meaning?.distance(between: s[q].text.lowercased(), and: start) ?? 1; nearness[q, default: [:]][start] = d; return d
        }
        v += max(-0.2, min(0.25, (1.05 - near) * 0.6))
        let shared = Set(Topics.terms(s[q].text)).intersection(Topics.terms(text)); v += min(0.15, Double(shared.count) * 0.06)
        var strong = 0.0; for (p, w) in Self.strong.dropFirst(3) where low.range(of: p, options: .regularExpression) != nil { strong += w }; v += min(0.3, strong * 0.3)
        let hits = { (p: String) -> Int in (try? NSRegularExpression(pattern: p))?.numberOfMatches(in: low, range: NSRange(low.startIndex..., in: low)) ?? 0 }
        v -= min(0.45, Double(hits(Self.pointing)) * 0.12)
        // Searching for words, and answers that only put the question off.
        v -= min(0.2, Double(hits(#"\b(um|uh|you know|i mean|let's say|something like)\b"#)) / Double(words) * 4)
        if low.prefix(160).range(of: #"\b(i (don'?t|do not) know|what do you mean|good question|before i answer|it depends|let me (show|see)|i can'?t (say|answer))\b"#, options: .regularExpression) != nil { v -= 0.15 }
        return max(0, min(1, v))
    }
    func time(_ r: ClosedRange<Int>) -> ClosedRange<Double> { s[r.lowerBound].start...s[r.upperBound].end }

    /// Rates one stretch as a whole. Nil when something essential is missing.
    func whole(_ r: ClosedRange<Int>, _ o: Opening, _ e: Double, _ target: Double) -> Passage? {
        let long = length(r); var c = o.clear, bad = o.missing
        // A question needs its answer, and an answer that is longer than the question.
        let asked = s[r].filter { $0.text.contains("?") }
        if o.asks {
            let q = r.prefix { s[$0].text.contains("?") || who[$0] != nil && who[$0] == who[r.lowerBound] && !turns(at: $0) || $0 == r.lowerBound }.count
            let rest = r.dropFirst(who[r.lowerBound] == nil ? 1 : q), words = rest.reduce(0) { $0 + s[$1].words.count }
            if words < 25 { c -= 0.35; bad.append("The question gets hardly any answer") } else { c += 0.08 }
        }
        // A new question near the end opens something the clip does not finish.
        if let last = r.last(where: { s[$0].text.contains("?") }), last > r.lowerBound, s[r.upperBound].end - s[last].start < min(9, long * 0.2), who[last] == nil || turns(at: last) { c -= 0.3; bad.append("A new question comes up at the end and is not answered") }
        if Double(asked.count) > Double(r.count) * 0.45, r.count > 5 { c -= 0.12 }
        // The show itself begins in here: what comes before is a teaser, and what follows is a greeting.
        if r.dropFirst().contains(where: { s[$0].text.range(of: Self.greeting, options: [.regularExpression, .caseInsensitive]) != nil }) { c -= 0.5; bad.append("The show begins in the middle of it") }
        // Lines that point at something never named, all through the clip.
        let backs = r.dropFirst().prefix(max(3, r.count / 3)).filter { s[$0].text.lowercased().range(of: #"\b(we talked about|you mentioned|as (we|you|i) (said|mentioned|discussed)|earlier (on|today|in)|you told me (earlier|before)|in (the|your|my) book|on (the|this) (card|page|table|screen)|the \d+(st|nd|rd|th)? (hindrances?|steps?|rules?|virtues?))\b"#, options: .regularExpression) != nil }.count
        if backs > 0 { c -= min(0.3, 0.14 * Double(backs)); bad.append("It keeps referring to something said earlier") }
        // The subject of the clip should be in its first few sentences.
        var n: [String: Int] = [:]; for i in r { for w in Set(Topics.terms(s[i].text)) { n[w, default: 0] += 1 } }
        let main = n.filter { $0.value >= 2 }.sorted { $0.value > $1.value }.prefix(6).map(\.key)
        if main.count >= 2 { let early = Set(r.prefix { s[$0].start - s[r.lowerBound].start < max(12, long * 0.25) }.flatMap { Topics.terms(s[$0].text) }); let share = Double(main.filter(early.contains).count) / Double(main.count); c += (share - 0.45) * 0.25; if share < 0.2 { bad.append("What it is about only becomes clear later") } }
        // Broken-off sentences and long silences make it hard to follow.
        let broken = r.filter { !s[$0].isComplete || !s[$0].isClear }.count; c -= min(0.25, Double(broken) / Double(r.count) * 0.6)
        let gaps = zip(r, r.dropFirst()).map { max(0, s[$1].start - s[$0].end - 1.2) }.reduce(0, +); c -= min(0.12, gaps / long * 0.3)
        c = max(0, min(1, c)); guard c >= 0.55 else { return nil }
        let fit = 1 - min(1, abs(long - target) / target) * 0.35
        return Passage(range: r, opening: o, ending: e, worth: (c * 0.38 + o.pull * 0.34 + e * 0.28) * fit, context: c, concerns: bad)
    }

    /// A list for checking the choices on real recordings.
    public static func report(_ t: Transcript, _ turns: [Turn], screen: [ScreenText], duration: Double) async throws -> String {
        var t = t; t.words = Voices.mark(t.words, turns); let s = t.sentences(), m = AppleLanguageModel()
        let began = Date(), ads = try await Adverts.find(s, screen: screen, duration: duration, promotes: { try await m.promotes($0) })
        var out = "adverts (\(String(format: "%.1f", Date().timeIntervalSince(began))) s):\n" + ads.map { a in "  \(clock(a.start)) to \(clock(a.end)) [\(Int(a.start))-\(Int(a.end))] \(a.kind) \(a.sure ? "sure" : "UNSURE") \(a.signs)\n     from: \(s.first { $0.start >= a.start - 0.1 }?.text.prefix(90) ?? "")\n     then: \(s.first { $0.start >= a.end - 0.1 }?.text.prefix(90) ?? "")" }.joined(separator: "\n")
        let p = Passages(s, walls: ads.map(\.range)), h = Highlighter(preferences: HighlightPreferences(), model: nil), then = Date()
        let f = p.exchanges(h, least: 18, most: 80, target: 45, count: 40)
        out += "\npassages \(f.count) (\(String(format: "%.1f", Date().timeIntervalSince(then))) s):\n" + f.map { x in "\(clock(s[x.range.lowerBound].start)) \(Int(p.length(x.range)))s worth \(Int(x.worth * 100)) context \(Int(x.context * 100)) pull \(Int(x.opening.pull * 100)) end \(Int(x.ending * 100)) \(x.concerns)\n   > \(s[x.range.lowerBound].words.dropFirst(x.opening.skip).map(\.text).joined(separator: " ").prefix(170))\n   . \(s[x.range.upperBound].text.suffix(130))" }.joined(separator: "\n")
        return out
    }
}
public enum Checks {
    /// For checking on real footage which parts of a conversation stand alone and where its adverts are.
    public static func passages(_ project: String, turns: URL?) async throws -> String {
        let store = try Store(); guard let p = try store.projects().first(where: { $0.id.lowercased().hasPrefix(project.lowercased()) }) else { throw PulsoError("No such project.") }
        guard let t = try store.load(Transcript.self, p, "transcript") else { throw PulsoError("No transcript yet.") }
        let v = try turns.map { Voices.ranked(try JSONDecoder().decode([Turn].self, from: Data(contentsOf: $0))) } ?? store.load([Turn].self, p, "voices") ?? []
        return try await Passages.report(t, v, screen: try store.load([ScreenText].self, p, "screen") ?? [], duration: t.words.last?.end ?? 0)
    }
}
