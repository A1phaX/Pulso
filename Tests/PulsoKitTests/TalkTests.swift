import Foundation
import Testing
@testable import PulsoKit

@Suite struct TalkTests {
    /// One sentence of `n` seconds for each text.
    static func transcript(_ lines: [String], each n: Double = 6) -> Transcript {
        var w: [Word] = []
        for (i, l) in lines.enumerated() { let p = (l + ".").split(separator: " "), d = (n - 0.8) / Double(p.count); for (j, x) in p.enumerated() { let a = Double(i) * n + Double(j) * d; w.append(Word(String(x), a, a + d * 0.9)) } }
        return Transcript(locale: "en-US", engine: "test", words: w)
    }
    static func candidate(_ id: String, _ a: Double, _ score: Double, _ text: String) -> Candidate {
        var s = Scores(); for (_, k, _) in Scores.weights { if let k = k as? WritableKeyPath<Scores, Double> { s[keyPath: k] = score } }
        return Candidate(id: id, start: a, end: a + 40, category: .interesting, scores: s, reasons: [], concerns: [], story: nil, part: nil, explanation: "", excerpt: text, proposedBy: "test", metadata: ClipMetadata())
    }

    @Test func longerRecordingsMayHaveMoreClipsButNeverMoreThanTwelve() {
        #expect([600, 2000, 5000, 7407, 20000].map { HighlightPreferences.most($0) } == [5, 7, 10, 12, 12])
    }
    @Test func advertsAndTeasersAreKnownByTheirChapterNames() {
        func c(_ t: String) -> Chapter { Chapter(title: t, start: 0, end: 60) }
        #expect(c("Ads").isAdvert && c("Sponsor: Acme").isAdvert && !c("Why adverts work on us").isTeaser && !c("Adding structure").isAdvert)
        #expect(c("Intro").isTeaser && !c("How I was introduced to my wife").isTeaser)
    }
    @Test func anOpeningCutFromLaterMomentsIsFound() throws {
        let best = ["Nobody ever told me that being angry was completely fine", "The day my father died I went straight back to work", "You will always recreate the feeling you are running from"]
        let filler = (0..<230).map { "Number \($0) is a plain remark about subject \($0 * 7) and nothing else here" }
        let s = Self.transcript(best + filler.prefix(60) + best + filler.suffix(170)).sentences()
        let end = try #require(Topics.teaserEnd(s, duration: 1500)); #expect(end > 12 && end < 25)
        #expect(Topics.teaserEnd(Self.transcript(Array(filler)).sentences(), duration: 1500) == nil)
    }
    @Test func twoClipsOnOneSubjectAreNotBothChosen() {
        let sleep = "Sleep repairs the brain and poor sleep ruins memory. Doctors measure sleep with a brain scan every night.", again = "Bad sleep damages memory because the brain repairs itself during sleep, and doctors see that in every brain scan at night.", money = "My first company lost all its money when the biggest customer cancelled the contract in March."
        let t = Topics(Self.transcript([sleep, again, money]).sentences()), a = Self.candidate("a", 0, 80, sleep), b = Self.candidate("b", 900, 79, again), c = Self.candidate("c", 1800, 70, money)
        #expect(t.likeness(a, b) > t.likeness(a, c) + 0.3)
        #expect(Highlighter.select([a, b, c], count: 2, duration: 3000, target: 45, topics: t).map(\.id) == ["a", "c"])
        #expect(Highlighter.select([a, b, c], count: 2, duration: 3000, target: 45).map(\.id) == ["a", "b"])
    }
    @Test func theLookFollowsTheRecordingUntilSomeonePicksOne() {
        var s = ExportSettings(); s.suit(.conversation)
        let talk = s.style; #expect(talk.name == "Conversation" && s.title.name == "Interview")
        s.suit(.gaming); #expect(s.style.name == "Gaming" && talk.size < s.style.size * 0.7 && talk.outline <= 6 && (talk.background?.a ?? 0) > 0.4)
        s.automaticLook = false; s.style = .boldPop; s.suit(.conversation); #expect(s.style.name == "Bold Pop" && s.title.name == "Interview")
    }
    @Test func bothWeightingsAddUpToTheSame() {
        #expect(abs(Scores.talk.reduce(0) { $0 + $1.2 } - Scores.weights.reduce(0) { $0 + $1.2 }) < 0.001)
    }
    @Test func ratingsThatAreAllTheSameStopCounting() {
        func m(_ i: Int, _ hook: Double, _ interest: Double) -> (ClosedRange<Int>, Moment?) { (i...i, Moment(first: i, last: i, category: .interesting, why: "", hook: hook, interest: interest, payoff: 5, standalone: 5, share: 5)) }
        let out = Highlighter.evened((0..<8).map { m($0, 10, Double($0 + 1)) } + [(9...9, nil)])
        #expect(out.count == 9 && out.last?.1 == nil)
        #expect(Set(out.compactMap { $0.1?.hook }) == [6]) // all tens, so all in the middle
        let i = out.compactMap { $0.1?.interest }; #expect(i == i.sorted() && i.first! >= 3 && i.last! <= 9 && i.last! - i.first! > 4)
        #expect(Highlighter.evened([m(0, 10, 9)]).first?.1?.hook == 10) // too few to compare
    }
    @Test func whatWasReadSurvivesBeingSaved() throws {
        let kept = try JSONEncoder().encode(["0-40": [Moment(first: 1, last: 3, category: .educational, why: "w", hook: 6, interest: 7, payoff: 5, standalone: 5, share: 5)]])
        #expect(try JSONDecoder().decode([String: [Moment]].self, from: kept)["0-40"]?.first?.interest == 7)
    }
    @Test func aTitleThatSaysTheOppositeIsRefused() {
        let said = "And so great decision making doesn't come from great logic. Great decision making comes from the fact that I can feel whatever comes my way."
        #expect(MetadataWriter.reverses("Great Decision Making Comes from Logic", said))
        #expect(!MetadataWriter.reverses("Great Decisions Don't Come from Logic", said))
        #expect(!MetadataWriter.reverses("Why Great Decision Making Needs Emotion", said))
        #expect(!MetadataWriter.reverses("Great Decision Making Starts with Feeling", said))
    }
    @Test func aClipBeginsAndEndsOnLinesThatStandAlone() {
        func say(_ lines: [String]) -> [Sentence] { var t = 0.0; return lines.map { l in let w = l.split(separator: " ").map { x -> Word in defer { t += 0.3 }; return Word(String(x), t, t + 0.28, confidence: 1) }; return Sentence(words: w) } }
        let s = say(["how many decisions did you make to not feel insecure?", "to not feel like you are inadequate.", "Why do smart people make bad decisions?", "Because they avoid one feeling, and that decides everything.", "Yeah.", "So what do we do about it?"]), h = Highlighter(preferences: HighlightPreferences(), model: nil)
        #expect(h.beginning(1, s) == 0 && h.beginning(2, s) > 1)
        #expect(h.closing(3, s) > 0.9 && h.closing(4, s) == 0 && h.closing(5, s) == 0)
    }
    @Test func aTitleMustBeAboutWhatIsSaidInTheClip() {
        let said = "When King was a teenager trying to get his short stories published, he hammered a nail into his bedroom wall and started impaling his rejection slips onto it."
        #expect(!MetadataWriter.belongs("Joe Hudson Set a Gym Goal Four Years Ago", said))
        #expect(MetadataWriter.belongs("How Stephen King Treated Rejection", said))
    }
    @Test func goodbyesAreNotClipsAndHingesAreCut() {
        #expect(Highlighter.farewell(["It's been an absolute honor.", "Thank you for being here.", "I bet this is the perfect video for you.", "Check this video out."]))
        #expect(!Highlighter.farewell(["My father said thank you for being here, and I cried.", "That was the last time we spoke."]))
        #expect(Highlighter.hinge("Is that connection is the root of so many problems.") == 2)
        #expect(Highlighter.hinge("Is that connection real?") == 0)
    }

    @Test func misheardWordsAreNotBuiltOn() {
        func said(_ t: String, _ at: Double, _ sure: Double) -> Sentence { Sentence(words: t.split(separator: " ").enumerated().map { Word(String($1), at + Double($0) * 0.3, at + Double($0) * 0.3 + 0.25, confidence: sure) }) }
        let line = Timeline(sentences: [said("Kumo short face.", 0, 0.14), said("We are here in the village.", 3, 0.8), said("I won.", 6, 0.1)], signals: Signals(loudness: [], events: []), sight: Sight(), recording: "A stream")
        let t = line.text(0, 10)
        #expect(t.contains("village") && !t.contains("Kumo") && !line.facts(0, 10).outcome.won)
    }
    @Test func accusationsNeedSomeoneToMakeThem() {
        #expect(MetadataWriter.accuses("Nova Called Out for Fibbing", "He said the food is ready"))
        #expect(!MetadataWriter.accuses("Nova Called Out for Lying", "You are a liar and you know it"))
        #expect(!MetadataWriter.accuses("Nova Serves Dinner", "The food is ready"))
    }
    @Test func placeStampsAreNotNames() {
        #expect(Timeline.isStamp("En.87.07L37.37L37.072") && Timeline.isStamp("26.0123, 107.51"))
        #expect(!Timeline.isStamp("3.85 M") && !Timeline.isStamp("ROUND 1") && !Timeline.isStamp("$10,000 CHALLENGE"))
    }
    @Test func coversDoNotListThings() {
        #expect(MetadataWriter.cover("blue hoodie, pink, white", title: "Why Do Women Laugh at Nova?", plain: "x") == "Why Do Women Laugh at Nova?")
        #expect(MetadataWriter.cover("Nova vs robot", title: "Nova Lost to a Robot", plain: "x") == "Nova Lost to a Robot")
        #expect(MetadataWriter.cover("Nova vs robot", title: "Why Nova Thinks That the Robot Should Never Have Been Allowed to Run", plain: "x") == "Nova vs robot")
    }
    @Test func bigWords() {
        for t in ["LATER..", "SWITCHING SIDES", "WE GON RUN IT BACK"] { #expect(Eyes.isBanner(t), "\(t)") }
        for t in ["bailun", "24:37 1", "TED", "Paper", "A1 B2 33 44"] { #expect(!Eyes.isBanner(t), "\(t)") }
    }
}
