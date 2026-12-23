import Foundation
import Testing
@testable import PulsoKit

@Suite struct CorrectionTests {
    let words = ["He", "sold", "4000000", "movies.", "Get", "a", "bigger", "nail."].enumerated().map { Word($1, Double($0), Double($0) + 0.8) }
    @Test func correctingOneWordKeepsEveryTime() {
        let w = CaptionEditing.retype(words, 0..<4, "He sold four movies.")
        #expect(w.map(\.text).prefix(4) == ["He", "sold", "four", "movies."] && w.map(\.start) == words.map(\.start))
    }
    @Test func moreOrFewerWordsShareTheTimeOfThoseTheyReplace() {
        let more = CaptionEditing.retype(words, 0..<4, "He sold four million movies.")
        #expect(more.count == 9 && more[2].start == 2 && abs(more[3].end - 2.8) < 0.001 && more[4] == words[3])
        let fewer = CaptionEditing.retype(words, 4..<8, "Bigger nail.")
        #expect(fewer.count == 6 && fewer[4].start == 4 && fewer[5].start == 7)
        let added = CaptionEditing.retype(words, 0..<4, "He sold 4000000 good movies.")
        #expect(zip(added, added.dropFirst()).allSatisfy { $0.end <= $1.start + 0.001 } && added.count == 9)
        #expect(CaptionEditing.retype(words, 0..<4, " ").count == 4)
    }
    @Test func ownBreaksDecideTheLines() {
        var s = CaptionStyle.preset("Conversation")!; s.wordsPerLine = 4; s.lines = 2
        #expect(CaptionLayout.blocks(CaptionEditing.split(words, after: 1), style: s).first?.words.count == 2)
        let joined = CaptionLayout.blocks(CaptionEditing.join(words, 0..<4, 4..<8), style: s)
        #expect(joined.count == 1 && CaptionEditing.fits(words, s))
        #expect(CaptionLayout.blocks(words, style: s).flatMap(\.words).count == 8)
    }
    @Test func movingALineStopsAtItsNeighbours() {
        let w = CaptionEditing.shift(words, 2..<4, by: 5); #expect(abs(w[3].end - words[4].start) < 0.001 && w[4] == words[4])
        #expect(abs(CaptionEditing.shift(words, 2..<4, by: -5)[2].start - words[1].end) < 0.001)
    }
    @Test func aLongerCutKeepsTheTranscriptOutsideTheCorrection() {
        let t = Transcript(locale: "en-US", engine: "test", words: words), c = Correction(start: 0, end: 4, words: CaptionEditing.retype(Array(words[..<4]), 0..<4, "He sold four movies."))
        #expect(c.apply(t, 0, 8).map(\.text).joined(separator: " ") == "He sold four movies. Get a bigger nail.")
        #expect(c.apply(t, 4, 8).count == 4)
    }
    @Test func longNumbersReadLikeWords() {
        func r(_ t: String) -> String { Word(t, 0, 1).readable.text }
        #expect(r("4000000") == "4 million" && r("$100000000000.") == "$100 billion." && r("1000000s") == "millions" && r("2500000") == "2.5 million")
        #expect(r("1234567") == "1234567" && r("50,000") == "50,000" && r("1974,") == "1974," && r("4000000.5") == "4000000.5")
    }
    @Test func captionsStandUnderAWholePicture() {
        var s = ExportSettings(); s.style = .preset("Conversation")!
        var i = MediaInfo(); i.width = 1920; i.height = 1080
        let j = RenderJob(source: URL(fileURLWithPath: "/x"), info: i, start: 0, end: 5, words: [], settings: s)
        #expect(j.drop(whole: false) == 0 && s.style.position + j.drop(whole: true) > 0.7)
        s.aspect = .landscape; #expect(RenderJob(source: j.source, info: i, start: 0, end: 5, words: [], settings: s).drop(whole: true) == 0)
    }
    @Test func nothingTakenBackIsLeftStanding() {
        #expect(Highlighter.takesBack("That did not happen.") && Highlighter.takesBack("I\u{2019}m kidding, of course.") && !Highlighter.takesBack("It happened often."))
        #expect(Highlighter.pointsAhead("Well, it means everything's fine until this happens.") && !Highlighter.pointsAhead("He won the race.") && !Highlighter.pointsAhead("Why do you do this?"))
        let lines = ["They called me about the thesis I had written in only three days that week.", "And they said it is the best one we have ever seen.", "That did not happen.", "It was a very bad thesis and everyone knew it at once."]
        var at = 0.0; let words = lines.flatMap { l in l.split(separator: " ").map { w -> Word in defer { at += 0.8 }; return Word(String(w), at, at + 0.7) } }
        let s = Transcript(locale: "en", engine: "test", words: words).sentences()
        var p = HighlightPreferences(); p.target = 20; p.minimum = 10; p.maximum = 60
        if s.count == 4, let r = Highlighter(preferences: p, model: nil).fit(0...1, s) { #expect(r.upperBound >= 2) } else { Issue.record("no clip") }
    }
    @Test func anAudienceDoesNotMakeAStream() {
        let sig = Signals(loudness: [Float](repeating: -20, count: Int(600 / Signals.step)), events: (0..<60).map { SoundEvent(kind: .laughter, start: Double($0) * 10, end: Double($0) * 10 + 2, confidence: 0.9) })
        #expect(Highlighter.focus(.automatic, recording: "Inside the Mind of a Master Procrastinator", text: "so in college I had to write a lot of papers", sig) == .conversation)
        #expect(Highlighter.focus(.automatic, recording: "IRL stream with chat", text: "chat did you see that", sig) == .streamer)
    }
}
