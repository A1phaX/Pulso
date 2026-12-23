import CoreGraphics
import Foundation
import Testing
@testable import PulsoKit

struct ExtrasTests {
    func words(_ t: [(String, Double, Double)]) -> [Word] { t.map { Word($0.0, $0.1, $0.2) } }
    @Test func pausesAndFillersGoButAirStays() {
        let w = words([("So", 0, 0.3), ("um", 0.6, 0.9), ("I", 1.2, 1.3), ("I", 1.5, 1.6), ("won.", 1.7, 2), ("Then", 4, 4.3), ("left", 4.4, 4.7)])
        let c = Tighten.short(start: 0, end: 5, words: w, keep: [])
        #expect(c.count == 2 && c[0].lowerBound > 0.35 && c[0].upperBound > 1.3 && c[1].lowerBound >= 2.2 && c[1].upperBound <= 3.9)
        #expect(Tighten.short(start: 0, end: 5, words: w, keep: [2.5...3]).count == 1) // a laugh in the pause
        #expect(Tighten.short(start: 0, end: 5, words: words([("no", 0, 0.3), ("no", 0.4, 0.7)]), keep: []).isEmpty)
        #expect(zip(c, c.dropFirst()).allSatisfy { $0.upperBound < $1.lowerBound })
    }
    @Test func swearWordsAreCoveredAndOthersAreNot() {
        var e = Extras(); #expect(!e.isBad("shit")); e.bleep = .tone
        for w in ["fuck", "Fucking,", "shit!", "SHITTY"] { #expect(e.isBad(w)) }
        for w in ["Dickens", "shiitake", "class", "assassin", "pass"] { #expect(!e.isBad(w)) }
        #expect(e.masked("Well shit happens.") == "Well s*** happens.")
        e.badWords = ["banana"]; #expect(e.isBad("bananas") && !e.isBad("fuck"))
    }
    @Test func cutWordsLeaveTheCaptions() {
        var s = ExportSettings(); s.extras.bleep = .mute; var i = MediaInfo(); i.width = 1920; i.height = 1080
        let w = words([("So", 0, 0.3), ("um", 0.6, 0.9), ("shit", 1.2, 1.5)])
        let j = RenderJob(source: URL(fileURLWithPath: "/x"), info: i, start: 0, end: 2, words: w, settings: s, skips: Tighten.short(start: 0, end: 2, words: w, keep: []))
        #expect(j.clipWords.map(\.text) == ["So", "s***"] && j.bleeps.count == 1 && j.duration < 1.6)
    }
    @Test func cameraBoxKeepsItsShape() {
        let b = Facecam.shaped(CGRect(x: 0.8, y: 0.7, width: 0.2, height: 0.2), source: 16 / 9, panel: Facecam.panelAspect((1080, 1920), 0.4))
        #expect(b.maxX <= 1.0001 && b.maxY <= 1.0001 && abs(b.width * 16 / 9 / b.height - 1080 / 768) < 0.01)
        let p = Facecam.split(b, source: 16 / 9, out: CGSize(width: 1080, height: 1920), share: 0.4, below: true)
        #expect(p[0].to.minY == 0.6 && p[1].to.height == 0.6 && p[1].from.maxX <= 1)
    }
    @Test func reactionsMoveInAndOut() {
        var j = RenderJob(source: URL(fileURLWithPath: "/x"), info: MediaInfo(), start: 10, end: 30, words: [], settings: ExportSettings()); j.reactions = [15]
        #expect(j.punch(4.9) == 1 && j.punch(5.5) > 1.2 && j.punch(7) == 1)
    }
    @Test func oldProjectsStillOpen() throws {
        #expect(try JSONDecoder().decode(ExportSettings.self, from: Data("{\"fps\":60}".utf8)).extras == Extras())
    }
}
