import CoreGraphics
import Foundation
import Testing
@testable import PulsoKit

/// Words at a steady pace. "|" inserts a pause of one second.
func speak(_ text: String, from t0: Double = 0, each d: Double = 0.4) -> [Word] {
    var t = t0, out: [Word] = []
    for w in text.split(separator: " ") { if w == "|" { t += 1 } else { out.append(Word(String(w), t, t + d * 0.9)); t += d } }
    return out
}
func transcript(_ w: [Word]) -> Transcript { Transcript(locale: "en_US", engine: "test", words: w) }
let quiet = Signals(loudness: [Float](repeating: -30, count: 6000), events: [])

@Suite struct Sentences {
    @Test func splitsOnPunctuationPauseAndLength() {
        #expect(transcript(speak("Hello there. How are you? | | fine thanks")).sentences().map(\.text) == ["Hello there.", "How are you?", "fine thanks"])
        #expect(transcript(speak("one two | | three")).sentences().count == 2)
        #expect(transcript(speak(Array(repeating: "word", count: 100).joined(separator: " "))).sentences().allSatisfy { $0.words.count <= 45 })
    }
    @Test func recogniserRunsBecomeWords() {
        var w: [Word] = []
        AppleTranscriber.append(" big dog", 1, 2, 0.9, to: &w); AppleTranscriber.append("!", 2, 2.1, 0.9, to: &w); AppleTranscriber.append("  ", 2, 3, 0.9, to: &w)
        #expect(w.map(\.text) == ["big", "dog!"]); #expect(w[0].end == w[1].start)
    }
}

@Suite struct Highlights {
    let s = transcript(speak((0..<60).map { "Sentence number \($0) has exactly eight words here." }.joined(separator: " "))).sentences()
    func finder(_ target: Double) -> Highlighter { var p = HighlightPreferences(); p.target = target; return Highlighter(preferences: p, model: nil) }

    @Test(arguments: [15.0, 30, 45, 90]) func fitsWholeSentencesNearTarget(_ target: Double) throws {
        let h = finder(target), r = try #require(h.fit(20...22, s)), d = s[r.upperBound].end - s[r.lowerBound].start
        #expect(r.contains(20) && r.contains(22)); #expect(d <= h.preferences.flexMaximum && d >= h.preferences.flexMinimum * 0.98)
    }
    @Test func unfinishedStoryGrowsForward() throws { // the model stopped too early, but the story goes on
        let r = try #require(finder(30).fit(20...22, s, story: 20...40))
        #expect(r.lowerBound == 20 && r.upperBound >= 27)
    }
    @Test func neighbouringPiecesJoin() {
        func m(_ i: Double) -> Moment { Moment(first: 0, last: 0, category: .funny, why: "", hook: 5, interest: i, payoff: 5, standalone: 5, share: 5) }
        #expect(finder(45).join([(8...10, m(7)), (2...7, m(5)), (30...31, m(5))], s).map(\.0) == [2...10, 30...31])
    }
    @Test func longMomentKeepsItsPayoff() throws { #expect(try #require(finder(20).fit(0...40, s)).upperBound == 40) }
    @Test func completeMomentIsNotPaddedToTarget() throws {
        let r = try #require(finder(45).fit(12...15, s, story: 10...19)) // 32 s of real content
        #expect(r == 10...19)
    }
    @Test func avoidsStartingMidSentence() {
        let a = Sentence(words: speak("we went to the")), b = Sentence(words: speak("big old shop.", from: 1.6))
        #expect(finder(45).openingPenalty(b, after: a) > 0.5)
    }
    @Test func clipsStayOnOneSideOfAFade() async throws {
        let cut = (s[29].end + s[30].start) / 2
        let out = try await finder(30).find(transcript(s.flatMap(\.words)), quiet, duration: 200, breaks: { a, b in cut > a && cut < b ? [(cut - 0.01)...(cut + 0.01)] : [] }).candidates
        #expect(!out.isEmpty && out.allSatisfy { $0.end <= cut + 0.5 || $0.start >= cut - 0.5 })
        #expect(Highlighter.section(around: 28...35, s, [cut]) == 30...59); #expect(Highlighter.section(around: 3...4, s, []) == nil)
    }
    @Test func titlesDoNotRepeatTheRecordingName() {
        #expect(MetadataWriter.repeats("Show vs The Robots - Last one", "Show vs The Robots..")); #expect(!MetadataWriter.repeats("He loses to a robot in football", "Show vs The Robots.."))
    }
    @Test func laughAfterTheEndIsKept() {
        let sig = Signals(loudness: quiet.loudness, events: [SoundEvent(kind: .laughter, start: s[59].end + 0.2, end: s[59].end + 2, confidence: 0.9)])
        #expect(finder(45).cutPoints(50...59, s, sig, duration: 500).1 >= s[59].end + 1.9)
    }
    @Test func selectionIsDistinct() async throws {
        // The sample repeats its words, and talk never keeps two clips on one subject, so this looks at time alone.
        var f = finder(20); f.preferences.focus = .streamer
        let out = try await f.find(transcript(s.flatMap(\.words)), quiet, duration: 200).candidates
        #expect(out.count > 2)
        for (i, a) in out.enumerated() { for b in out[(i + 1)...] { #expect(Highlighter.overlap(a.start...a.end, b.start...b.end) <= 0.2) } }
        #expect(out.map(\.scores.overall) == out.map(\.scores.overall).sorted(by: >))
    }
    @Test func windowsCoverEverySentence() {
        let w = Highlighter.windows(s, words: 100, overlap: 20)
        #expect(Set(w.flatMap { Array($0) }) == Set(s.indices)); #expect(zip(w, w.dropFirst()).allSatisfy { $1.lowerBound < $0.upperBound && $1.lowerBound > $0.lowerBound })
    }
    @Test func noSpeechIsAClearError() async { await #expect(throws: PulsoError.self) { try await finder(45).find(transcript([]), quiet, duration: 10) } }
    @Test func weightsSumToOne() { #expect(abs(Scores.weights.reduce(0) { $0 + $1.2 } - 1) < 1e-9) }
    @Test func inventedFactsAreRejected() {
        let t = "I delivered a wedding cake with 11 cheesecakes in London"
        #expect(MetadataWriter.isGrounded("The wedding cake disaster", in: t)); #expect(MetadataWriter.isGrounded("11 cheesecakes", in: t))
        #expect(!MetadataWriter.isGrounded("He made 500 cakes", in: t)); #expect(!MetadataWriter.isGrounded("What happened in Paris yesterday", in: t))
    }
}

@Suite struct Captions {
    let words = speak("Honestly, I never told anyone this. | On the second day I delivered a wedding cake to the wrong wedding, and nobody noticed at all. Extraordinarily complicated misunderstandings happened.")
    @Test(arguments: CaptionStyle.presets) func everyPresetKeepsAllWordsInOrderAndOnScreen(_ style: CaptionStyle) {
        for a in AspectRatio.allCases {
            let r = CaptionRenderer(words: words, style: style, canvas: CGSize(width: a.size.width, height: a.size.height))
            #expect(r.blocks.flatMap(\.words) == words)
            for (i, b) in r.blocks.enumerated() {
                #expect(b.end > b.start); #expect(b.lines.count <= style.lines); #expect(r.safe.insetBy(dx: -4, dy: -4).contains(r.bounds(i)), "\(style.name) \(a.rawValue) \(b.text)")
                if i > 0 { #expect(b.start >= r.blocks[i - 1].end - 1e-9) }
            }
            #expect(r.image(at: words[1].start + 0.05) != nil); #expect(r.image(at: 999) == nil)
        }
    }
    @Test func blocksDoNotStraddleSentences() {
        for b in CaptionLayout.blocks(words, style: .boldPop) { #expect(!b.words.dropLast().contains { $0.text.hasSuffix(".") }, "\(b.text)") }
    }
    @Test func srtFormat() { #expect(CaptionLayout.srt([CaptionBlock(lines: [[Word("Hi", 0, 1)]], start: 3661.5, end: 3662)]) == "1\n01:01:01,500 --> 01:01:02,000\nHi\n") }
    @Test func timingOffsetIsMeasured() {
        let late = words.map { Word($0.text, $0.start + 0.25, $0.end + 0.25) }, o = QualityCheck.offsets(words, late)
        #expect(o.count == words.count && o.allSatisfy { abs($0 - 0.25) < 1e-9 })
    }
}

@Suite struct Camera {
    let crop = (width: 0.316, height: 1.0)
    func face(_ x: Double, _ mouth: Double) -> Face { Face(x: x - 0.06, y: 0.3, width: 0.12, height: 0.2, mouth: mouth) }
    func scene(_ n: Int, cuts: [Int] = [], _ f: (Int) -> [Face]) -> SceneAnalysis { SceneAnalysis(fps: 30, frames: n, cuts: cuts, samples: stride(from: 0, to: n, by: 5).map { FaceSample(frame: $0, faces: f($0)) }) }

    @Test func followsWhoeverTalks() {
        let p = CameraPlanner.plan(scene(600) { i in let m = i / 5 % 2 == 0 ? 0.2 : 0.0; return [face(0.2, i < 300 ? m : 0), face(0.8, i >= 300 ? m : 0)] }, crop: crop, followSpeaker: true)
        #expect(abs(p.x[150] - 0.2) < 0.03); #expect(abs(p.x[450] - 0.8) < 0.03); #expect(p.tracked == 1)
        #expect(zip(p.x, p.x.dropFirst()).filter { abs($0 - $1) > 0.1 }.count == 1) // one clean switch
    }
    @Test func ignoresJitter() {
        let p = CameraPlanner.plan(scene(300) { i in [face(0.5 + (i / 5 % 2 == 0 ? 0.012 : -0.012), 0)] }, crop: crop, followSpeaker: true)
        #expect(p.x.max()! - p.x.min()! < 0.001)
    }
    @Test func staysInsideTheFrameAndMovesSmoothly() {
        let p = CameraPlanner.plan(scene(300) { i in [face(0.05 + Double(i) / 300 * 0.9, 0)] }, crop: crop, followSpeaker: true)
        #expect(p.x.min()! >= crop.width / 2 - 1e-9 && p.x.max()! <= 1 - crop.width / 2 + 1e-9); #expect(zip(p.x, p.x.dropFirst()).allSatisfy { abs($0 - $1) < 0.02 })
    }
    @Test func reframesExactlyAtACut() {
        let p = CameraPlanner.plan(scene(200, cuts: [100]) { [face($0 < 100 ? 0.25 : 0.75, 0)] }, crop: crop, followSpeaker: true)
        #expect(abs(p.x[99] - 0.25) < 0.01 && abs(p.x[100] - 0.75) < 0.01)
    }
    @Test func centresWithoutFaces() { let p = CameraPlanner.plan(scene(60) { _ in [] }, crop: crop, followSpeaker: true); #expect(p.tracked == 0 && p.x.allSatisfy { $0 == 0.5 }) }
    @Test func cutDetectorIgnoresMotion() {
        var c = CutDetector(); var hits: [Int] = []
        for i in 0..<60 { if c.isCut([Double](repeating: i < 40 ? 60 + Double(i) : 180, count: 144)) { hits.append(i) } }
        #expect(hits == [40])
    }
}
