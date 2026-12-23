import Foundation
import Testing
@testable import PulsoKit

struct ToolsTests {
    func said(_ t: String, from: Double = 0, each: Double = 0.4) -> [Word] { t.split(separator: " ").enumerated().map { Word(String($1), from + Double($0) * each, from + Double($0) * each + each * 0.8) } }

    @Test func translatedWordsKeepTheTimeOfTheSpeech() {
        let old = said("I never thought that this would work"), new = CaptionTranslator.spread("Nunca pensé que esto fuera a funcionar de verdad", over: old)
        #expect(new.count == 9 && new[0].start >= old[0].start - 0.01 && new.last!.end <= old.last!.end + 0.06)
        #expect(zip(new, new.dropFirst()).allSatisfy { $0.start <= $1.start })
        #expect(CaptionTranslator.spread("", over: old).isEmpty)
    }
    @Test func aTranslationStaysOutOfPausesInTheSpeech() {
        let old = said("one two") + said("three four", from: 10), new = CaptionTranslator.spread("uno dos tres cuatro", over: old)
        #expect(new.allSatisfy { $0.start < 1 || $0.start >= 9.9 })
    }
    @Test func aTranslationIsOnlyUsedForTheWordsItWasMadeFrom() {
        #expect(TranslatedWords.mark(said("a b c")) == TranslatedWords.mark(said("a b c")))
        #expect(TranslatedWords.mark(said("a b c")) != TranslatedWords.mark(said("a b d")) && TranslatedWords.mark(said("a b c")) != TranslatedWords.mark(said("a b c", from: 3)))
    }

    func job(_ skips: [ClosedRange<Double>] = [], fps: Double = 60000.0 / 1001) -> (RenderJob, Candidate) {
        var i = MediaInfo(); i.duration = 600; i.width = 1920; i.height = 1080; i.fps = fps; i.videoCodec = "h264"; i.audioCodec = "aac"
        let c = Candidate(id: "a", start: 100, end: 130, category: .funny, scores: Scores(), reasons: [], excerpt: "", proposedBy: "", metadata: { var m = ClipMetadata(); m.titles = ["Tom & \"Jerry\" <3"]; return m }())
        return (RenderJob(source: URL(fileURLWithPath: "/tmp/a video & more.mp4"), info: i, start: 100, end: 130, words: [], settings: ExportSettings(), skips: skips), c)
    }
    @Test func editorsCountFramesTheirWay() {
        #expect(EditorFile.rate(59.94005994) == (60000, 1001) && EditorFile.rate(29.97002997) == (30000, 1001) && EditorFile.rate(23.976) == (24000, 1001))
        #expect(EditorFile.rate(60) == (60, 1) && EditorFile.rate(25) == (25, 1) && EditorFile.rate(24) == (24, 1) && EditorFile.rate(30) == (30, 1))
    }
    @Test func leftOutPartsAreCutsOnTheTimeline() {
        let k = EditorFile.kept(job([105...107, 120...121]).0, 30)
        #expect(k == [3000..<3150, 3210..<3600, 3630..<3900])
    }
    @Test(arguments: EditorFile.Kind.allCases) func editorFilesAreWellFormed(_ k: EditorFile.Kind) throws {
        let x = EditorFile.make([job([105...107]), job()], project: "A & B", k), d = try XMLDocument(xmlString: x)
        #expect(try d.nodes(forXPath: k == .finalCut ? "//asset-clip" : "//video/track/clipitem").count == 3)
        #expect(try d.nodes(forXPath: k == .finalCut ? "//project" : "//sequence").count == 2)
        #expect(x.contains("Tom &amp; &quot;Jerry&quot; &lt;3"))
        if k == .premiere { // starts where the one before ended, and is as long on the timeline as in the recording
            let s = try d.nodes(forXPath: "//sequence[1]/media/video/track/clipitem").map { n in try ["start", "end", "in", "out"].map { Int(try n.nodes(forXPath: $0)[0].stringValue!)! } }
            #expect(s[0][0] == 0 && s[1][0] == s[0][1] && s.allSatisfy { $0[1] - $0[0] == $0[3] - $0[2] })
            #expect(try d.nodes(forXPath: "//file[@id='file-1'][pathurl]").count == 1)
        }
    }
    @Test func aGameKeepsItsLookWhateverIsSaidInIt() {
        var s = ExportSettings(); s.suit(.gaming, .conversation); #expect(s.style.name == "Gaming")
        s.suit(.conversation, .conversation); #expect(s.style.name == "Conversation"); s.suit(.streamer, .other); #expect(s.style.name == "Bold Pop")
    }
    @Test func halfReadSignsAreNotNames() {
        func t(_ a: Double, _ w: String) -> ScreenText { ScreenText(start: a, end: a + 2, text: w, size: 0.05) }
        let shown = [t(10, "SAUVETAGF"), t(20, "VICTORY"), t(30, "PIRI")] + (0..<6).map { t(Double($0) * 10, "NinjaFriend") }
        let line = Timeline(sentences: [Sentence(words: said("where is piri now"))], signals: quiet, sight: Sight(texts: shown), recording: "PROP HUNT")
        let odd = MetadataWriter.glimpsed(line, "PROP HUNT")
        #expect(odd.contains("sauvetagf") && !odd.contains("victory") && !odd.contains("piri") && !odd.contains("ninjafriend"))
    }
    @Test func onlyRealFontsAreAdded() {
        let u = FileManager.default.temporaryDirectory.appending(path: "x.ttf"); try? Data("nope".utf8).write(to: u); defer { try? FileManager.default.removeItem(at: u) }
        #expect(throws: PulsoError.self) { try OwnFonts.add(u) }
        #expect(OwnFonts.families(URL(fileURLWithPath: "/System/Library/Fonts/Supplemental/Georgia.ttf")) == ["Georgia"])
    }
}
