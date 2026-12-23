import Foundation
import NaturalLanguage

private extension String { func quoted(_ on: Bool) -> String { on ? "\u{201C}\(self)\u{201D}" : self } }

/// Writes titles, then throws out the ones an editor would: vague, invented, reversed or repeated.
public enum MetadataWriter {
    /// True when a title states what the speaker denies: "Great Decisions Come from Logic" after "great decisions don't come from logic".
    static func reverses(_ title: String, _ spoken: String) -> Bool {
        func bare(_ t: String) -> [String] { t.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split { !($0.isLetter || $0 == "'") }.map(String.init) }
        func no(_ w: String) -> Bool { w.hasSuffix("n't") || ["not", "never", "no", "nobody", "nothing", "without", "cannot", "isn", "stop", "stops"].contains(w) }
        func stem(_ w: String) -> String { w.count > 4 && w.hasSuffix("s") ? String(w.dropLast()) : w }
        let t = bare(title); guard !t.contains(where: no), !title.contains("?"), !["why", "how"].contains(t.first ?? "") else { return false }
        let key = Set(t.filter { $0.count > 3 && !["what", "from", "with", "that", "your", "when", "have", "makes", "make"].contains($0) }.map(stem)); guard key.count >= 2 else { return false }
        for x in spoken.split(whereSeparator: { ".?!".contains($0) }) {
            let w = bare(String(x)); guard let i = w.firstIndex(where: no) else { continue }
            let all = Set(w.map(stem)), after = Set(w[(i + 1)...].prefix(7).map(stem))
            if Double(key.intersection(all).count) >= Double(key.count) * 0.8, !key.isDisjoint(with: after) { return true }
        }
        return false
    }
    static func sentences(_ t: String) -> [String] { var out: [String] = []; t.enumerateSubstrings(in: t.startIndex..., options: .bySentences) { s, _, _, _ in if let s { out.append(s.trimmingCharacters(in: .whitespaces)) } }; return out }
    /// Whether a title is about this clip: most of its meaningful words, or close forms of them, are said in it.
    static func belongs(_ title: String, _ spoken: String) -> Bool {
        let said = content(spoken), key = content(title).filter { !["learn", "people", "someone", "explain", "problem", "change", "help", "helps"].contains($0) }; guard !key.isEmpty else { return false }
        func near(_ a: String, _ b: String) -> Bool { a == b || (min(a.count, b.count) >= 4 && a.commonPrefix(with: b).count >= max(4, min(a.count, b.count) - 3)) }
        return Double(key.filter { k in said.contains { near(k, $0) } }.count) >= Double(key.count) * 0.5
    }
    /// A line is unsupported if it names a number or a person, place or organisation that the clip never mentions.
    static func isGrounded(_ line: String, in text: String) -> Bool {
        let source = Set(Timeline.words(text)), words = line.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if words.contains(where: { $0.contains(where: \.isNumber) && !source.contains($0.lowercased()) }) { return false }
        let tagger = NLTagger(tagSchemes: [.nameType]); tagger.string = line
        var ok = true
        tagger.enumerateTags(in: line.startIndex..<line.endIndex, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation]) { tag, r in
            if let tag, [.personalName, .placeName, .organizationName].contains(tag), !source.contains(line[r].lowercased()) { ok = false }
            return ok
        }
        return ok
    }

    static func repeats(_ title: String, _ recording: String) -> Bool {
        func set(_ s: String) -> Set<String> { Set(Timeline.words(s).filter { $0.count > 1 }) }
        let a = set(title), b = set(recording)
        return !b.isEmpty && a.intersection(b).count * 10 >= b.count * 8 && a.subtracting(b).count < 3
    }

    static let common: Set<String> = ["the", "a", "an", "and", "or", "but", "of", "to", "in", "on", "at", "for", "with", "his", "her", "he", "she", "it", "this", "that", "they", "their", "was", "is", "are", "be", "you", "your", "i", "my", "me", "we", "what", "when", "how", "why", "who", "did", "do", "does", "can", "will", "just", "so", "not", "s", "t", "from", "by", "as", "if", "up", "out"]
    static let vague: Set<String> = ["amazing", "crazy", "funny", "random", "epic", "insane", "moment", "moments", "reaction", "reactions", "happened", "next", "video", "clip", "gameplay", "unexpected", "surprising", "wild", "best", "ever", "must", "see", "watch", "wait", "unbelievable", "incredible", "hilarious", "know", "thing", "things", "something"]
    /// Words that say something specific.
    static func content(_ t: String) -> Set<String> { Set(Timeline.words(t).filter { $0.count > 2 && !common.contains($0) && !vague.contains($0) }) }
    static func isVague(_ t: String) -> Bool { content(t).isEmpty || t.lowercased().range(of: #"\b(funny|crazy|best|amazing|epic|insane|wild|hilarious|unexpected) (stream(er)? |gaming |live )?(moments?|reactions?|gameplay|clips?)\b|goes wrong|what happen(s|ed) next|you won't believe"#, options: .regularExpression) != nil }
    /// How a title is built, so a set of clips does not repeat one pattern.
    static func shape(_ t: String) -> String {
        let w = Timeline.words(t); guard let f = w.first else { return "" }
        if t.hasPrefix("\u{201C}") { return "quote" }
        if t.contains("?") { return "question" }
        if f == "when" || t.lowercased().hasPrefix("the moment") { return "when" }
        if w.contains("thought") || w.contains("sure") || w.contains("expected") { return "belief" }
        return "statement"
    }

    static let winning: Set<String> = ["beat", "beats", "beating", "defeat", "defeats", "defeated", "beaten", "wins", "won", "win", "outruns", "outran", "outpaces", "outpaced", "outjumps", "outsmarts", "scores", "scored", "conquers", "destroys", "destroyed", "crushes"]
    static let losing: Set<String> = ["loses", "lost", "lose", "losing", "loss", "fails", "failed"]
    /// What the title says became of the person the clip follows. Nil when it leaves the result open.
    /// `rivals` are the others in the story: a rival's defeat is the hero's win, and the other way round.
    static func claim(_ title: String, hero: String, rivals: String = "", questions: Bool = false) -> Outcome? {
        let w = Timeline.words(title), me = Set(Timeline.words(hero).filter { $0.count > 3 }).union(["he", "she", "i", "we"])
        if (title.contains("?") && !questions) || !Set(w).isDisjoint(with: ["can", "could", "will", "would", "try", "tries", "tried", "almost", "nearly", "couldn", "didn", "can't", "never", "vs", "thought", "thinks", "believes", "believed", "expects", "expected", "hopes", "wants", "sure"]) { return nil }
        guard let v = w.firstIndex(where: { winning.contains($0) || losing.contains($0) }) else { return nil }
        // "admission of defeat", "in defeat", "his defeat": the noun is a loss for whoever the sentence is about.
        let noun = w[v] == "defeat" && v > 0 && ["of", "in", "to", "a", "the", "his", "her", "their", "another", "with", "after"].contains(w[v - 1])
        func isMe(_ x: String) -> Bool { me.contains { x == $0 || ($0.count > 4 && x.count > 4 && (x.hasSuffix($0) || $0.hasSuffix(x))) } }
        let passive = w.dropFirst(v).contains("by") || (v > 0 && ["defeated", "beaten", "outplayed", "destroyed", "eliminated", "crushed"].contains(w[v]) && !Set(w[max(0, v - 3)..<v]).isDisjoint(with: ["is", "was", "gets", "got", "get", "are", "were", "being", "been"])), before = w[..<v].contains(where: isMe), after = w[(v + 1)...].contains(where: isMe)
        if noun { return before ? Outcome(lost: true) : nil }
        if !before {
            let them = Set(Timeline.words(rivals).filter { $0.count > 3 }).subtracting(me)
            func isThem(_ x: String) -> Bool { them.contains { x == $0 || x + "s" == $0 || $0 + "s" == x } }
            if w[..<v].contains(where: isThem) { return (winning.contains(w[v]) != passive) ? Outcome(lost: true) : Outcome(won: true) }
        }
        guard before || after else { return nil }
        let good = winning.contains(w[v]) != passive
        return good == before ? Outcome(won: true) : Outcome(lost: true)
    }
    /// A result may only be claimed when the recording shows or says it.
    static func agrees(_ title: String, hero: String, rivals: String = "", with o: Outcome) -> Bool {
        guard let c = claim(title, hero: hero, rivals: rivals) else { return true }
        return c.won ? o.won : o.lost
    }

    static func rivals(_ s: Story?) -> String { s?.who.split(whereSeparator: { ",&".contains($0) }).dropFirst().joined(separator: " ") ?? "" }
    /// Sentences whose results the recording does not support are dropped, one by one.
    static func honest(_ t: String, _ s: Story?, _ o: Outcome) -> String {
        let hero = s?.who.split(whereSeparator: { ",&".contains($0) }).first.map(String.init) ?? ""
        var out: [String] = []
        // Split by hand: names such as iShowSpeed start small, which hides sentence breaks from the system.
        for x in t.replacingOccurrences(of: #"(?<=[.!?])\s+"#, with: "\n", options: .regularExpression).split(separator: "\n").map(String.init) { if x.components(separatedBy: ", but ").allSatisfy({ agrees($0, hero: hero, rivals: rivals(s), with: o) }) { out.append(x) } }
        return out.joined(separator: " ")
    }
    /// The picture reader sees "a man in a red shirt" where everyone else sees the person the channel belongs to.
    static func naming(_ t: String, _ hero: String?) -> String {
        // The model copies the shouting of on-screen labels: "iShowSpeed LOSES to Robot".
        let t = t.split(separator: " ", omittingEmptySubsequences: false).map { w -> String in let k = w.lowercased(); return w.count > 2 && w == w.uppercased() && winning.union(losing).contains(k.trimmingCharacters(in: .punctuationCharacters)) ? k : String(w) }.joined(separator: " ")
        guard let hero, !hero.isEmpty else { return t }
        let once = t.replacingOccurrences(of: #"\b([Tt]he|[Aa]) (young )?(man|woman|guy|person|player) (in|with|wearing) (the |a |an )?([a-z]+ )?(red|blue|black|white|green|yellow|grey|gray|orange|pink|purple)( [a-z]*(shirt|hoodie|jacket|top|outfit|jersey))?"#, with: hero, options: .regularExpression)
            .replacingOccurrences(of: #"\bMan in (Red|Blue|Black|White|Green)( Shirt)?\b"#, with: hero, options: .regularExpression)
        return once.replacingOccurrences(of: "\(hero) and \(hero)", with: hero)
    }

    /// Small models drop letters from unusual names.
    static func fixNames(_ t: String, _ recording: String) -> String {
        let names = recording.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 6 }
        return t.split(separator: " ", omittingEmptySubsequences: false).map { part -> String in
            let core = part.trimmingCharacters(in: .punctuationCharacters)
            guard core.count >= 5, let n = names.first(where: { $0.lowercased() != core.lowercased() && $0.lowercased().hasSuffix(core.lowercased()) && $0.count - core.count <= 2 }) else { return String(part) }
            return part.replacingOccurrences(of: core, with: n)
        }.joined(separator: " ")
    }

    /// Higher is better. Nil means the title may not be used.
    static func rate(_ t: String, _ c: Candidate, known: String, spoken: String, recording: String, outcome: Outcome, activity: Set<String> = [], guessed: Set<String> = [], feats: [String] = [], used: [String]) -> Double? {
        let n = t.split(separator: " ").count, k = content(t)
        guard n >= 3, n <= 13, t.count <= 75, !t.split(separator: " ").contains(where: { Timeline.isStamp(String($0)) }), !isVague(t), !swears(t), isGrounded(t, in: known), !repeats(t, recording) else { return nil }
        let hero = c.story?.who.split(whereSeparator: { ",&".contains($0) }).first.map(String.init) ?? "", rivals = rivals(c.story)
        guard agrees(t, hero: hero, rivals: rivals, with: outcome), !measures(t, spoken) else { return nil }
        let names = Set(Timeline.words(recording)).subtracting(common), talk = c.scores.lens == .conversation
        if used.contains(where: { alike(t, $0, names: names) }) { return nil }
        let story = content((c.story?.text ?? "") + " " + c.excerpt), heart = content((c.story?.event ?? "") + " " + (c.story?.ending ?? ""))
        let borrowed = zip(Timeline.words(t), Timeline.words(t).dropFirst()).filter { recording.lowercased().contains("\($0) \($1)") }.count
        var r = Double(min(4, k.intersection(story).subtracting(names).count)) * 0.5 + Double(min(4, k.intersection(heart).subtracting(names).count)) * 0.6 // says what happens here
        let person = Set(Timeline.words(hero)).subtracting(common)
        r += k.intersection(person.isDisjoint(with: names) ? names : person).isEmpty ? 0 : talk ? 0.3 : 1.2 // says who
        // How long a stream runs and how many people watch it is true of every clip in it.
        if !Set(Timeline.words(t)).isDisjoint(with: ["stream", "streams", "livestream", "livestreams", "streaming", "hour", "hours", "subs", "subscribers", "viewers"]) { r -= 1.5 }
        if ["someone", "somebody", "viewer", "viewers", "channel", "player", "character"].contains(Timeline.words(t).first ?? "") { r -= 1.2 }
        if !feats.isEmpty, feats.contains(where: { t.lowercased().contains($0.lowercased()) }) { r += 3 } // the game itself announced it
        r -= Double(min(3, k.intersection(guessed).count)) * 1.3 // rests on what the picture reader thought it saw
        if let v = claim(t, hero: hero, rivals: rivals, questions: true) { r += (v.won ? outcome.won : outcome.lost) ? (t.contains("?") ? 1.6 : 3.4) : -0.5 } // a proven result is the strongest thing to say
        // "Thinks", "hears" and "stands" describe a person. A title should say what happened.
        if !Set(Timeline.words(t).prefix(4)).isDisjoint(with: ["thinks", "believes", "hears", "says", "calls", "claims", "watches", "stands", "bends", "walks", "looks", "faces", "competes", "gets", "think", "believe", "hear", "say", "call", "claim", "watch", "stand", "bend", "walk", "look", "face", "compete", "get", "lifts", "lift", "waits", "wait", "shouts", "shout", "yells", "yell", "mentions", "mention", "asks", "ask"]) { r -= 1.4 }
        // What someone thinks is nearly always the model's guess, so such a title is a last resort.
        if !Set(Timeline.words(t)).isDisjoint(with: ["thinks", "believes", "expects", "assumes", "doubts"]), !t.contains("?") { r -= 3 }
        // "Does he dodge the robot?" promises an answer that the clip rarely gives.
        if let f = Timeline.words(t).first, ["do", "does", "did", "is", "are", "was"].contains(f) { r -= talk ? 1.6 : 3 }
        if isEmpty(t) { r -= 2.5 }
        if talk {
            // "Joe Explains Shame" reports on the conversation. A title should say the thing itself.
            if !Set(Timeline.words(t)).isDisjoint(with: ["explains", "explain", "discusses", "discuss", "shares", "share", "talks", "talk", "reveals", "describes", "says", "asks", "suggests", "emphasizes", "highlights", "argues", "recounts", "reflects", "conversation", "podcast", "episode", "guest", "host", "speaker"]) { r -= 2.2 }
            if ["why", "how", "what"].contains(Timeline.words(t).first ?? "") { r += 0.5 }
        }
        // Nobody losing is a result too, when someone says so.
        if ties(t), ties(spoken) { r += 2.4 }
        r += k.intersection(activity).isEmpty ? 0 : 1 // names the activity
        r -= Double(max(0, borrowed - 1)) * 0.8 // the recording's own title fits every clip
        if t.range(of: #"\bthe (speaker|interviewee|interviewer|host|guest)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { r -= 3.4 }
        if t.lowercased().range(of: #"^((a|the) )?(man|woman|person|people|men|women|group|crowd|someone|speaker)\b"#, options: .regularExpression) != nil { r -= hero.isEmpty ? 1.5 : 3.4 } // nobody clicks on a stranger when the one they know is there
        else if t.lowercased().range(of: #"(shirt|\b(a|the) (man|woman|person)\b|\bsomeone\b)"#, options: .regularExpression) != nil { r -= hero.isEmpty ? 1.5 : 2 } // describes a picture, not a story
        r -= t.contains(":") ? 1.5 : 0; r -= hasVerb(t) ? 0 : 1.5; r -= n > 10 ? 0.6 : 0; r -= t.contains(",") && !t.hasPrefix("\u{201C}") ? 1.2 : 0
        r -= Double(used.filter { shape($0) == shape(t) }.count) / Double(max(3, used.count)) * 2.4 // keep the set varied
        if let f = Timeline.words(t).first, let u = used.last.flatMap({ Timeline.words($0).first }), f == u { r -= 0.6 }
        r += Double(vague.intersection(Timeline.words(t)).count) * -0.4
        // A name heard once is often misheard, or only a comparison.
        let tagger = NLTagger(tagSchemes: [.nameType]); tagger.string = t
        tagger.enumerateTags(in: t.startIndex..<t.endIndex, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation]) { tag, range in
            let w = t[range].lowercased()
            if tag == .personalName, !names.contains(w), Timeline.words(spoken).filter({ $0 == w }).count < 2 { r -= 2.5 }
            return true
        }
        return r
    }

    /// Says one side was faster, stronger or shorter when nobody in the clip said so. The model gets these the wrong way round:
    /// it called a 3.85 m jump shorter than a 2.81 m one.
    static func measures(_ t: String, _ spoken: String) -> Bool {
        guard !t.contains("?") else { return false }
        let said = Set(Timeline.words(spoken)), w = Timeline.words(t)
        return w.indices.contains { ["shorter", "longer", "farther", "further", "higher", "lower", "faster", "slower", "stronger", "weaker", "quicker", "taller"].contains(w[$0]) && !(w[$0] == "longer" && $0 > 0 && w[$0 - 1] == "no") && !said.contains(w[$0]) }
    }
    static func measured(_ t: String, _ spoken: String) -> String {
        prune(t) { measures($0, spoken) }
    }
    /// Says something burned or blew up when the only sign of it is slang. "It's on fire" is praise far more often than an alarm,
    /// and the model turned it into "How Does a Robot Catch Fire in a Fight?". `solid` is what was said and shown, without guesses about the picture.
    static func alarms(_ t: String, _ solid: String) -> Bool {
        guard !t.hasPrefix("\u{201C}"), t.range(of: #"\b(on fire|(catch|catches|catching|caught|sets?|setting) (on )?fire|flames|ablaze|burning|fires? (incident|accident|hazard|emergency|breaks out|broke out|starts|started)|explod(e|es|ed|ing)|explosions?|bl(ow|ows|ew|owing) up)\b"#, options: [.regularExpression, .caseInsensitive]) != nil else { return false }
        let plain = solid.replacingOccurrences(of: #"\bon fire\b"#, with: "", options: [.regularExpression, .caseInsensitive])
        return plain.range(of: #"\b(fire|flames?|ablaze|burn\w*|smok(e|ing)|extinguisher|explo\w+|bl(ow|ows|ew|owing) up)\b"#, options: [.regularExpression, .caseInsensitive]) == nil
    }
    static func sober(_ t: String, _ solid: String) -> String {
        prune(t) { alarms($0, solid) }
    }
    /// Takes out what `bad` refuses. A sentence keeps its opening when that stands on its own: "A robot is lifted and appears to be on fire."
    static func prune(_ t: String, _ bad: (String) -> Bool) -> String {
        t.replacingOccurrences(of: #"(?<=[.!?])\s+"#, with: "\n", options: .regularExpression).split(separator: "\n").map(String.init).compactMap { line -> String? in
            guard bad(line) else { return line }
            // The longest opening that ends before a joining word and holds nothing refused.
            var ends: [String.Index] = [], from = line.startIndex
            while let j = line.range(of: #",? (and|but|while|as|before|after) "#, options: .regularExpression, range: from..<line.endIndex) { ends.append(j.lowerBound); from = line.index(before: j.upperBound) }
            return ends.reversed().map { String(line[..<$0]) }.first { !bad($0) && $0.split(separator: " ").count >= 3 }.map { $0 + "." }
        }.joined(separator: " ")
    }
    /// The same sentence twice says nothing new.
    static func once(_ t: String) -> String {
        var seen = Set<String>()
        return t.replacingOccurrences(of: #"(?<=[.!?])\s+"#, with: "\n", options: .regularExpression).split(separator: "\n").map(String.init).filter { seen.insert(Timeline.words($0).joined(separator: " ")).inserted }.joined(separator: " ")
    }
    /// The timeline without the picture reader's guesses.
    static func solid(_ timeline: String, _ facts: [String]) -> String { timeline.split(separator: "\n").filter { !$0.contains(" SEEN") }.joined(separator: " ") + " " + facts.joined(separator: " ") }
    static func people(_ who: String) -> [String] { who.replacingOccurrences(of: #",? and | vs\.? |&"#, with: ",", options: .regularExpression).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !echoes($0) } }
    /// Headings of the instructions the model was given. It has taken "Established facts" for the name of a player.
    static func echoes(_ t: String) -> Bool { t.range(of: #"\b(established facts?|on[- ]screen text|recording title|the timeline|its timeline)\b|^(on screen|said|seen|timeline|unknown|none|n/a)$"#, options: [.regularExpression, .caseInsensitive]) != nil }
    static func ties(_ t: String) -> Bool { !Set(Timeline.words(t)).isDisjoint(with: ["tie", "ties", "tied", "draw", "draws"]) }
    /// Two clips of one recording share its names, so only the other words show whether two titles say the same.
    static func alike(_ a: String, _ b: String, names: Set<String>) -> Bool {
        func own(_ t: String) -> Set<String> { let k = content(t), o = k.filter { !names.contains($0) && !names.contains($0 + "s") }; return o.isEmpty ? k : o }
        let x = own(a), y = own(b)
        return !x.isEmpty && !y.isEmpty && Double(x.intersection(y).count) / Double(min(x.count, y.count)) > 0.75
    }
    /// The plainest strong title: who won or lost, against whom, at what. Built from established facts, so it cannot be wrong about the result.
    static func result(_ name: String, rival: String, activity: String?, _ o: Outcome, recording: String, known: String) -> String? {
        guard !name.isEmpty, let activity else { return nil }
        // Screens label contests "FASTEST" or "STRONGEST", which is not what anyone calls them.
        let label = activity.trimmingCharacters(in: CharacterSet(charactersIn: " .\"'")).lowercased(), plain = ["fastest": "race", "speed": "race", "strongest": "strength contest", "strength": "strength contest"][label]
        let act = plain ?? label, w = Timeline.words(act)
        let own = content(act).subtracting(["challenge", "challenges", "game", "games", "contest", "match", "competition", "none", "robot", "robots", "event", "live", "stream", "streams", "streaming", "livestream", "gaming", "gameplay", "video", "talk", "chat", "celebration", "hour"])
        guard !own.isEmpty, w.count <= 3, plain != nil || own.contains(where: { a in Timeline.words(known).contains { $0.count > 2 && $0.prefix(4) == a.prefix(4) } }) else { return nil }
        // Only a rival the recording is about is named. A second "who" can also be an object, such as a truck.
        let r = rival.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"^(the|a|an) "#, with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespaces), about = Set(Timeline.words(recording))
        let last = Timeline.words(r).last ?? "", fits = !last.isEmpty && (about.contains(last) || about.contains(last + "s")), plural = last.hasSuffix("s")
        let whom = fits ? (plural || Timeline.words(r).count > 1 ? r : "a " + r) : ""
        let what = "\(plain != nil ? "in a" : own.contains("race") || own.contains("football") || own.contains("soccer") ? "in" : "at") \(act)"
        if o.won == o.lost { return whom.isEmpty ? nil : "\(name) Takes On \(whom) \(what)" } // no clear result, so none is claimed
        return "\(name) \(o.won ? (whom.isEmpty ? "Wins" : "Beats \(whom)") : (whom.isEmpty ? "Loses" : "Loses to \(whom)")) \(what)"
    }
    /// Says someone was attacked, chased or blocked when only the picture reader thought so. It called a robot walking past
    /// a football "charging at" a person.
    static func assaults(_ t: String, _ solid: String) -> Bool {
        // "Shot by a figure" names who did it. Somebody has to say so, or the screen has to show it.
        if let r = t.range(of: #"\b(shot|killed|hit|caught|beaten|eliminated|attacked|knocked out|taken out|stabbed|robbed|betrayed) by\b"#, options: [.regularExpression, .caseInsensitive]), solid.range(of: String(t[r]), options: .caseInsensitive) == nil { return true }
        let said = Timeline.words(solid); var rest = t[...]
        while let r = rest.range(of: #"\b(charg(e|es|ed|ing) (at|toward|into)|chas(e|es|ed|ing)|attack\w*|dodg\w+|lung(e|es|ed|ing)|tackl\w+|punch\w*|slam\w*|block\w*|shov\w+|(rush|sprint|run|race)\w* (at|toward|towards|after)|ran (at|after))\b"#, options: [.regularExpression, .caseInsensitive]) {
            let w = Timeline.words(String(rest[r])).first ?? ""
            if !said.contains(where: { $0.prefix(4) == w.prefix(4) }) { return true }
            rest = rest[r.upperBound...]
        }
        return false
    }
    /// The small model sometimes writes "JollyZ shout". One person shouts.
    static let actions: Set<String> = ["try", "think", "shout", "run", "hide", "say", "see", "hear", "get", "go", "win", "lose", "find", "ask", "tell", "scream", "yell", "laugh", "react", "spot", "take", "make", "give", "escape", "meet", "beat", "reach", "sprint", "fall", "sit", "stand", "realize", "believe", "want", "need", "keep", "leave", "learn", "panic", "wonder", "admit", "explain", "have", "do", "play", "jump", "watch"]
    static func agree(_ t: String, _ hero: String?) -> String {
        guard let hero, !hero.isEmpty, !hero.lowercased().contains(" and "), t.lowercased().hasPrefix(hero.lowercased() + " ") else { return t }
        var w = t.dropFirst(hero.count + 1).split(separator: " ", omittingEmptySubsequences: false).map(String.init); guard let first = w.first else { return t }
        let tail = String(first.reversed().prefix { !$0.isLetter }.reversed()), v = String(first.dropLast(tail.count)), l = v.lowercased(); guard actions.contains(l) else { return t }
        let form = l == "have" ? (v == "have" ? "has" : "Has") : l.hasSuffix("y") && !"aeiou".contains(l.dropLast().last ?? "a") ? v.dropLast() + "ies" : ["s", "sh", "ch", "x", "z", "o"].contains { l.hasSuffix($0) } ? v + "es" : v + "s"
        w[0] = form + tail; return t.prefix(hero.count) + " " + w.joined(separator: " ")
    }
    /// Only someone who speaks can be followed by a quotation: "Tries, 'Stop'" is not a sentence.
    static func misquotes(_ t: String) -> Bool {
        guard let r = t.range(of: #"\w+, ?['\u2018\u201C"]"#, options: .regularExpression) else { return false }
        return !["says", "shouts", "asks", "screams", "yells", "tells", "jokes", "admits", "warns", "replies", "answers", "explains", "said", "adds", "insists"].contains(Timeline.words(String(t[r])).first ?? "")
    }
    /// Calls someone a liar, a cheat or worse. That needs somebody in the clip to say so in words that were clearly heard.
    static func accuses(_ t: String, _ solid: String) -> Bool {
        let groups: [Set<String>] = [["lying", "lie", "lies", "lied", "liar", "liars", "fib", "fibs", "fibbing", "fibbed", "dishonest"], ["cheat", "cheats", "cheated", "cheating", "cheater"], ["steal", "steals", "stole", "stolen", "stealing", "thief", "robs", "robbed"], ["scam", "scams", "scammed", "scammer", "fraud"], ["inappropriate", "inappropriately", "pervert", "creep", "creepy", "harass", "harasses", "harassed", "harassing"], ["racist", "racism", "sexist"], ["drunk", "drugs", "drugged"]]
        let w = Set(Timeline.words(t)), said = Set(Timeline.words(solid)); return groups.contains { !$0.isDisjoint(with: w) && $0.isDisjoint(with: said) }
    }
    /// Words for the cover: the title, unless it is too long to read at a glance.
    static func cover(_ t: String, title: String, plain: String) -> String {
        let n = title.split(separator: " ").count
        return (3...9).contains(n) || t.contains(",") && n < 12 ? title.replacingOccurrences(of: "\u{201C}", with: "").replacingOccurrences(of: "\u{201D}", with: "") : t.isEmpty || t.contains(",") ? plain : t
    }
    /// Whether the title states a result that the established facts confirm.
    static func proven(_ t: String, _ story: Story?, _ outcome: Outcome) -> Bool {
        let hero = story?.who.split(whereSeparator: { ",&".contains($0) }).first.map(String.init) ?? ""
        guard let v = claim(t, hero: hero, rivals: rivals(story)) else { return false }
        return v.won ? outcome.won && !outcome.lost : outcome.lost && !outcome.won
    }
    /// Swearing stays in the captions if it was said, but not in the headline of someone's post.
    static func swears(_ t: String) -> Bool { Timeline.words(t).contains { w in ["fuck", "shit", "bitch", "cunt", "nigg", "fagg", "whore", "slut", "motherf"].contains { w.hasPrefix($0) } || ["ass", "asshole", "dick", "pussy", "bullshit"].contains(w) } }
    static func clean(_ t: String) -> String { let r = t.split(separator: " ").filter { !swears(String($0)) }.joined(separator: " "); return r.split(separator: " ").count >= 2 ? r : t }
    /// "Loses to Robot at Strongest" borrows half a label from the screen.
    static func tidy(_ t: String) -> String { t.replacingOccurrences(of: #" (at|in|for) (the )?(strongest|fastest|biggest|best|highest|longest|smartest|toughest)[.!]?$"#, with: "", options: [.regularExpression, .caseInsensitive]) }
    /// Says only that a game was being played, or that something was heard or seen.
    static func isEmpty(_ t: String) -> Bool { onlyReacts(t) || t.range(of: #"\b(something|everything|it all) (shifts?|shifted|happens?|happened|changes|changed|goes wrong|feels off|unexpected)\b"#, options: [.regularExpression, .caseInsensitive]) != nil || t.range(of: #"\bplay(s|ed|ing)? (a |the |this |his |her |their )?(video )?game\b|\bplays (?!dead|out|along|it|a trick|a prank|dumb)|\b(hears|reacts? to|gets alert)\b"#, options: [.regularExpression, .caseInsensitive]) != nil }

    /// Capitalises the main words and leaves names such as iShowSpeed and GTA alone.
    /// Titles already used go along so that they are not repeated, and the small model has taken its subject from them instead: a birthday
    /// clip was titled after the push ups of another clip. True when a line has a word that only those titles have.
    static func borrows(_ t: String, from used: [String], own: String) -> Bool {
        func stem(_ w: String) -> String { w.count > 4 && w.hasSuffix("s") ? String(w.dropLast()) : w }
        // What anybody does in any clip says nothing about the subject.
        let foreign = Set(used.flatMap { content($0) }.map(stem)).subtracting(Timeline.words(own).map(stem)).subtracting(actions).subtracting(actions.map { stem($0 + "s") })
        return !foreign.isDisjoint(with: content(t).map(stem))
    }
    /// A record is only broken when somebody says so or the screen shows it.
    static func boasts(_ t: String, _ solid: String) -> Bool {
        t.range(of: #"\b(breaks?|breaking|broke|broken|sets?|beats?|new|world|smash(es|ed)?)\b.*\brecords?\b"#, options: [.regularExpression, .caseInsensitive]) != nil && !Timeline.words(solid).contains { $0.hasPrefix("record") }
    }
    /// "Chat Says They Can't Do It" makes one person of everybody who is watching.
    static func castsChat(_ t: String) -> Bool { t.range(of: #"^(the )?chat (says|asks|thinks|believes|wants|tries|wins|loses|beats|gets|can't|can|cannot|laughs|shouts|yells|faces|watches|struggles|helps|holds|is|was|has)\b|\b(and|with|against|vs\.?|beats|asks) chat\b"#, options: [.regularExpression, .caseInsensitive]) != nil }
    /// "People Laugh and Cheer" tells how nobody in particular felt and leaves out about what.
    static func onlyReacts(_ t: String) -> Bool {
        let verb = #"(laugh|cheer|clap|applaud|react|scream|shout|yell|watch|smile|celebrate|stare|gasp|look|listen)(s|es|ed|d)?( (loudly|together|on|along|again))?"#
        return t.range(of: #"^(the |some |all )?(people|everyone|everybody|crowds?|a crowd|fans|viewers|audience|onlookers|someone|others|they|a man|a woman|a person) "# + verb + "((,| and|, and) " + verb + ")*[.!]?$", options: [.regularExpression, .caseInsensitive]) != nil
    }
    static func headline(_ t: String) -> String {
        let small: Set<String> = ["a", "an", "the", "and", "or", "but", "of", "to", "in", "on", "at", "for", "with", "by", "from", "as", "vs"]
        let parts = t.trimmingCharacters(in: CharacterSet(charactersIn: " .\u{201C}\u{201D}\"")).split(separator: " ").map(String.init)
        return parts.enumerated().map { i, w in
            guard w == w.lowercased(), i == 0 || i == parts.count - 1 || !small.contains(w), let k = w.firstIndex(where: \.isLetter), !w[..<k].contains(where: \.isNumber) else { return w }
            return w.replacingCharacters(in: k...k, with: w[k].uppercased())
        }.joined(separator: " ").quoted(t.hasPrefix("\u{201C}"))
    }
    static func hasVerb(_ t: String) -> Bool {
        let g = NLTagger(tagSchemes: [.lexicalClass]), t = t.lowercased(); g.string = t; var yes = false
        g.enumerateTags(in: t.startIndex..<t.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, _ in if tag == .verb { yes = true }; return !yes }
        return yes
    }

    static func fallback(_ c: Candidate, used: [String] = []) -> ClipMetadata {
        var m = ClipMetadata()
        func short(_ t: String) -> String { t.count > 62 ? t.prefix(62).split(separator: " ").dropLast().joined(separator: " ") + "…" : t }
        let said = c.excerpt.split(whereSeparator: { ".?!".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }
        let first = said.first { $0.split(separator: " ").count >= 3 } ?? c.excerpt
        var told = c.story?.event.trimmingCharacters(in: CharacterSet(charactersIn: ". ")) ?? ""
        if told.count > 75 { for cut in [", ", " while ", " as ", " and ", " because "] { if let r = told.range(of: cut), told[..<r.lowerBound].split(separator: " ").count >= 4, told[..<r.lowerBound].count <= 75 { told = String(told[..<r.lowerBound]); break } } }
        // A line that starts by joining on to something, or that is thinking aloud, makes no title.
        let clean4 = said.filter { let w = Timeline.words($0); return (4...11).contains(w.count) && !Highlighter.fillers.contains(w[0]) && !Highlighter.dangling.contains(w[0]) && !["we", "this", "there", "there's"].contains(w[0]) && !["let's just say", "you know", "i mean", "for instance", "sort of", "kind of"].contains(where: $0.lowercased().contains) }
        let strongest = clean4.max { content($0).count < content($1).count } ?? said.filter { $0.split(separator: " ").count >= 4 }.max { content($0).count < content($1).count } ?? first
        m.titles = [short(clean(told.isEmpty || told.count > 75 ? strongest : told))]; m.hooks = [first.split(separator: " ").prefix(8).joined(separator: " ")]
        m.description = c.story.map { once([$0.setup, $0.event].filter { !$0.isEmpty }.joined(separator: " ")) } ?? String(c.excerpt.prefix(160))
        m.hashtags = ["#\(c.category.rawValue)", "#clips"]; m.thumbnailText = first.split(separator: " ").prefix(4).joined(separator: " ")
        return m
    }

    /// Odd words that the picture showed once or twice and that nobody says. They are half-read signs and name tags: a rescue helicopter
    /// marked SAUVETAGE became a person called SAUVETAGF.
    static func glimpsed(_ t: Timeline, _ recording: String) -> Set<String> {
        var seen: [String: Int] = [:]
        for x in t.sight.texts { for w in Set(Timeline.words(x.text)) where w.count >= 3 && !w.contains(where: \.isNumber) { seen[w, default: 0] += 1 } }
        let said = Set(t.sentences.flatMap { $0.words.map(\.bare) } + Timeline.words(recording + " " + (t.channel ?? ""))), words = NLEmbedding.wordEmbedding(for: .english)
        return Set(seen.filter { $0.value < 4 && !said.contains($0.key) && words?.contains($0.key) != true }.keys)
    }
    public static func write(_ c: Candidate, timeline: Timeline, recording: String = "", used: [String] = [], avoid: [String] = [], model: (any LanguageModel)?) async throws -> ClipMetadata {
        let odd = glimpsed(timeline, recording); func hasOdd(_ t: String) -> Bool { !odd.isDisjoint(with: Timeline.words(t)) }
        var c = c
        if var s = c.story, !odd.isEmpty {
            let who = people(s.who), real = who.filter { !hasOdd($0) }; if real.count < who.count { s.who = real.joined(separator: ", ") }
            for k in [\Story.setup, \.event, \.ending, \.cause] { s[keyPath: k] = prune(s[keyPath: k], hasOdd) }
            if s.event.isEmpty { s.event = c.excerpt.prefix(300).description }; c.story = s
        }
        let plain = fallback(c)
        guard let model, model.unavailableReason == nil else { return plain }
        let talk = c.scores.lens == .conversation, text = timeline.text(c.start, c.end).split(separator: "\n").filter { !hasOdd(String($0)) || !$0.contains(" ON SCREEN") }.joined(separator: "\n"), (results, outcome) = timeline.facts(c.start, c.end)
        // What was said before a conversation clip is another subject more often than not, and has ended up in titles.
        let facts = (talk ? [] : timeline.before(c.start)) + results
        do {
            let told = c.story ?? Story(event: c.excerpt.prefix(300).description)
            var m: ClipMetadata
            do { m = try await (talk ? model.talkMetadata : model.metadata)(told, text, facts, c.category, recording, used + avoid) }
            catch is CancellationError { throw CancellationError() }
            catch { // the model sometimes refuses because of one line in the timeline, while the story itself is fine
                log("metadata: \(c.id) retried from the story alone: \(error)")
                do { m = try await (talk ? model.talkMetadata : model.metadata)(told, "(not available)", results, c.category, recording, used + avoid) }
                catch where talk && !(error is CancellationError) && !(error is ModelAway) {
                    // Smaller pieces of the same passage usually get through.
                    m = plain; m.titles = []; let said = sentences(c.excerpt)
                    for part in [c.excerpt, said.prefix(said.count / 2).joined(separator: " "), said.suffix(said.count / 2).joined(separator: " "), said.dropFirst(said.count / 3).prefix(max(2, said.count / 3)).joined(separator: " ")] where m.titles.count < 3 { m.titles += (try? await model.idea(in: part)) ?? [] }
                    log("metadata: \(c.id) titled from parts: \(m.titles)"); if m.titles.isEmpty { throw error }
                }
            }
            m.titles = m.titles.map { agree(naming($0, timeline.hero), timeline.hero) }.filter { !misquotes($0) }; m.description = naming(m.description, timeline.hero)
            // Slang that was taken literally goes before anything is chosen.
            let sure = Self.solid(text, facts) + " " + recording
            m.titles.removeAll(where: echoes); m.hooks.removeAll(where: echoes); m.description = prune(m.description, echoes)
            m.titles.removeAll { alarms($0, sure) || assaults($0, sure) || accuses($0, sure) || hasOdd($0) }; m.hooks.removeAll { alarms($0, sure) || assaults($0, sure) || accuses($0, sure) || hasOdd($0) }; if hasOdd(m.thumbnailText) || accuses(m.thumbnailText, sure) { m.thumbnailText = plain.thumbnailText }; m.description = prune(m.description, hasOdd); m.description = prune(sober(m.description, sure)) { assaults($0, sure) || accuses($0, sure) }
            if alarms(m.thumbnailText, sure) { m.thumbnailText = plain.thumbnailText }
            let own = [text, facts.joined(separator: " "), recording, timeline.channel ?? "", told.who, told.setup, told.event, told.cause, told.ending, c.excerpt].joined(separator: " "), others = used
            func strange(_ t: String) -> Bool { borrows(t, from: others, own: own) || boasts(t, sure) || castsChat(t) }
            let taken = m.titles.filter(strange); if !taken.isEmpty { log("titles: \(c.id) not from this clip \(taken)") }
            m.titles.removeAll(where: strange); m.hooks.removeAll(where: strange); m.description = prune(m.description, strange)
            if strange(m.thumbnailText) { m.thumbnailText = plain.thumbnailText }
            if let a = m.activity, borrows(a, from: others, own: own) { m.activity = nil }
            m.hashtags.removeAll { h in others.contains { Timeline.words($0).joined().contains(h.dropFirst().lowercased()) } && !Timeline.words(own).joined().contains(h.dropFirst().lowercased()) }
            let activity = content(facts.filter { $0.contains("naming the activity") }.joined().split(separator: ":").last.map(String.init) ?? "").union(timeline.banners.filter { $0.start < c.end && $0.end > c.start && $0.size >= 0.1 && !Timeline.isResult($0.text) }.flatMap { content($0.text) })
        let known = text + " " + facts.joined(separator: " ") + " " + recording
            // Things only the picture reader mentions. Nobody says them and no text shows them.
            let pictured = text.split(separator: "\n").filter { $0.contains(" SEEN") }.joined(separator: " "), solid = sure
            // When hardly anything could be made out, the picture is the better witness.
            let inside = timeline.sentences.filter { $0.end > c.start && $0.start < c.end }, clear = inside.filter(\.isClear).reduce(0) { $0 + $1.words.count }, muffled = clear < 15 && clear * 2 < inside.reduce(0) { $0 + $1.words.count }
            let guessed = muffled ? [] : content(pictured).subtracting(content(solid))
            // "FIGHT!" on screen names the event better than the talk around it does.
            let fight = facts.contains { $0.contains("fight match") }, cast = people(told.who), name = cast.first ?? ""
            let feats = timeline.feats(c.start, c.end)
            func best(_ all: [String]) -> [String] {
                all.map { headline(fixNames($0, recording)) }.compactMap { t in rate(t, c, known: known, spoken: c.excerpt, recording: recording, outcome: outcome, activity: fight ? ["fight", "fights", "round"] : activity, guessed: guessed, feats: feats, used: used).map { (t, $0) } }.sorted { $0.1 > $1.1 }.map(\.0)
            }
            // When someone says the result themselves, their own words make an honest title.
            let quotes = timeline.sentences.filter { $0.start >= c.start && $0.end <= c.end && (5...10).contains($0.words.count) && $0.isComplete && (Timeline.states($0.text)) && $0.words.allSatisfy { $0.confidence > 0.5 } }.map { "\u{201C}\(headline($0.text))\u{201D}" }
            // For talk, the speaker's own sentence, but only word for word.
            let said = m.quote.flatMap { q -> [String]? in let w = Timeline.words(q); return (5...11).contains(w.count) && (" " + Timeline.words(c.excerpt).joined(separator: " ") + " ").contains(" " + w.joined(separator: " ") + " ") ? ["\u{201C}\(headline(q))\u{201D}"] : nil } ?? []
            let bout = fight && !name.isEmpty && outcome.won != outcome.lost ? ["\(name) \(outcome.won ? "Wins" : "Loses") the Fight"] : []
            let plainly = fight ? nil : result(name, rival: cast.dropFirst().first ?? "", activity: m.activity, outcome, recording: recording, known: known)
            let known1 = Set(Timeline.words(recording + " " + (timeline.channel ?? "")))
            // A game's own name is only added when the clip or its facts mention it.
            let game = m.activity.flatMap { a in content(a).isEmpty || !content(a).isSubset(of: content(known)) || a.split(separator: " ").count > 4 ? nil : a }
            let feat = feats.first.flatMap { f in name.isEmpty || known1.isDisjoint(with: Timeline.words(name)) ? nil : "\(name) Gets a \(f)\(game.map { " in \($0)" } ?? "")" }
            let proposed = (feat.map { [$0] } ?? []) + m.titles.map(tidy) + quotes.prefix(2) + said + bout + (plainly.map { [$0] } ?? [])
            m.titles = best(proposed)
            if talk {
                m.titles.removeAll { reverses($0, c.excerpt) }
                if !m.titles.isEmpty, let good = try? await model.reads(m.titles, said: c.excerpt) {
                    let bad = zip(m.titles, good).filter { !$0.1 }.map(\.0); if !bad.isEmpty { log("titles: \(c.id) badly put \(bad)") }
                    if good.contains(true) { m.titles = zip(m.titles, good).filter(\.1).map(\.0) }
                    else { m.titles = [] }
                }
                // Too little left to choose from, so ask once more in simpler words.
                if m.titles.count < 2, let more = try? await model.idea(in: c.excerpt) { m.titles = best(m.titles + more.filter { !reverses($0, c.excerpt) }) }
                m.titles.removeAll { !belongs($0, c.excerpt) }
                // "X means Y" claims a link. The small model makes such links up, so the speaker has to have made it.
                if !Timeline.words(c.excerpt).contains(where: { ["means", "mean", "meaning"].contains($0) }) { m.titles.removeAll { Timeline.words($0).contains("means") } }
                let leading = Array(m.titles.prefix(6))
                if let k = try? await model.bestTitle(leading, said: c.excerpt) { m.titles.remove(at: k); m.titles.insert(leading[k], at: 0) }
            }
            // Rules cannot tell who told a story, so the model reads the leading titles back against the clip.
            if m.titles.count > 1, let all = try? await model.supported(m.titles + [m.description, told.event], by: told, timeline: text, facts: facts), all.dropLast(2).contains(true) {
                // A win or loss proven by the screen or by speech needs no second opinion, and the model has wrongly turned such titles down.
                let n = m.titles.count, ok = zip(m.titles, all).map { t, yes in yes || proven(t, c.story, outcome) || (ties(t) && ties(c.excerpt)) || t == feat.map(headline) }
                if !all[n] { m.description = all[n + 1] ? told.event : "In their own words: \u{201C}\(c.excerpt.prefix(180).split(separator: " ").dropLast().joined(separator: " "))…\u{201D}" }
                m.titles = zip(m.titles, ok).filter(\.1).map(\.0) + zip(m.titles, ok).filter { !$0.1 }.map(\.0).filter { _ in ok.filter { $0 }.count < 2 }
            }
            log("titles: \(c.id) activity \(m.activity ?? "-"), who \(told.who), kept \(m.titles) of \(proposed)")
            if m.titles.isEmpty { m.titles = best([c.story?.event.trimmingCharacters(in: CharacterSet(charactersIn: ". ")) ?? ""] + plain.titles) }
            var had = Set<String>(); m.titles = m.titles.filter { had.insert(Timeline.words($0).joined(separator: " ")).inserted }
            if m.titles.isEmpty { m.titles = plain.titles }
            // The question itself is the honest hook of an interview clip: it is what the viewer stays to hear answered.
            if let q = try await asking(c, model, used: used) { m.titles.removeAll { $0 == q }; m.titles.insert(q, at: 0) }
            else if c.proposedBy == "interview" { m.titles = Self.addressed(m.titles) }
            let hero = c.story?.who ?? ""
            m.hooks = m.hooks.map { fixNames($0, recording) }.filter { !$0.isEmpty && isGrounded($0, in: known) && agrees($0, hero: hero, with: outcome) && !measures($0, c.excerpt) }
            if m.hooks.isEmpty { m.hooks = plain.hooks }
            if !isGrounded(m.description, in: known) || !agrees(m.description, hero: hero, with: outcome) { m.description = plain.description }
            m.description = fixNames(m.description, recording)
            let fair = measured(honest(m.description, c.story, outcome), c.excerpt); m.description = fair.isEmpty ? honest(plain.description, c.story, outcome) : fair
            if m.description.isEmpty { m.description = plain.description }
            m.description = once(m.description)
            if !isGrounded(m.thumbnailText, in: known) || measures(m.thumbnailText, c.excerpt) || !agrees(m.thumbnailText, hero: hero, with: outcome) { m.thumbnailText = plain.thumbnailText }
            m.thumbnailText = cover(m.thumbnailText, title: m.titles.first ?? "", plain: plain.thumbnailText)
            var seen = Set<String>(); m.hashtags = m.hashtags.filter { seen.insert($0.lowercased()).inserted }
            if alarms("caught fire", sure) { m.hashtags.removeAll { ["#fire", "#explosion", "#flames"].contains($0.lowercased()) } }
            if m.hashtags.isEmpty { m.hashtags = plain.hashtags }
            return m
        } catch is CancellationError { throw CancellationError() } catch { log("metadata: \(c.id) fell back: \(error)"); var m = plain; if let q = c.asks, !used.contains(q) { m.titles.insert(q, at: 0) }; return m }
    }
}
