import Foundation
import Testing
@testable import PulsoKit

@Suite struct EditingSpeedTests {
    func job(_ s: ExportSettings) -> RenderJob {
        var w: [Word] = []
        for i in 0..<200 { let t = Double(i) * 0.3; w.append(Word(i % 8 == 7 ? "end." : i % 4 == 3 ? "and," : "word", t, t + 0.28)) } // a sentence every 2.4 seconds
        var info = MediaInfo(); info.duration = 60; info.width = 1920; info.height = 1080
        return RenderJob(source: URL(fileURLWithPath: "/tmp/none.mp4"), info: info, start: 0, end: 60, words: w, settings: s, title: "", results: [], skips: [])
    }
    @Test func eachSpeedIsRecognisedAndDiffers() {
        for e in EditingSpeed.allCases { var s = ExportSettings(); e.apply(to: &s); #expect(EditingSpeed.of(s) == e, "\(e)") }
        func steps(_ e: EditingSpeed) -> Int { var s = ExportSettings(); e.apply(to: &s); return job(s).steps.count }
        #expect(steps(.recorded) == 0 && steps(.fast) > steps(.balanced) && steps(.balanced) > steps(.slow) && steps(.slow) >= 4)
    }
    @Test func aGlideNeverJumps() {
        var s = ExportSettings(); EditingSpeed.cinematic.apply(to: &s); let j = job(s), at = j.steps
        let v = stride(from: 0.0, to: 60, by: 1.0 / 30).map { j.closeness($0, at) }
        #expect(zip(v, v.dropFirst()).allSatisfy { abs($0 - $1) < 0.004 } && v.max()! > 1.08 && v.min()! < 1.005)
    }
    @Test func aReferenceDressesTheClipsButLeavesTheRestAlone() {
        var d = ReferenceDNA(); d.name = "Ref"; d.rhythm.shot = 1.8; d.rhythm.cuts = [1, 3, 5]; d.colour.saturation = 0.02
        var t = ReferenceDNA.Typography(); t.font = "Georgia"; t.uppercase = true; t.y = 0.3; t.size = 200; t.words = 3; d.type = t
        var m = ReferenceDNA.Sound(); m.music = 0.9; m.mood = .dramatic; d.sound = m
        var s = ExportSettings(); s.fps = 50; s.titles = false; d.dress(&s)
        #expect(s.style.font == "Georgia" && s.style.uppercase && s.style.size <= 128 && s.style.position >= 0.5 && s.style.outline > 0 && !s.automaticLook)
        #expect(s.music == .dramatic && s.grade.saturation == 0 && s.extras.trims && s.beat == 2 && s.fps == 50 && !s.titles)
        var k = ExportSettings(); let was = k; d.dress(&k, keeping: [.grading]); #expect(k.style == was.style && k.music == nil && k.grade != was.grade)
        d.sound = nil; d.type = nil; var q = was; q.music = .gaming; d.dress(&q); #expect(q.music == .gaming && q.style == was.style)
    }
}
