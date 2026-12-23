import Foundation
import Testing
@testable import PulsoKit

struct ReferenceTests {
    /// Three pictures one after another, each with its own pattern.
    private func picture(_ n: Int, light: Double = 1) -> [Double] { (0..<576).map { 16 + light * Double(20 + (($0 * (7 + n * 5) + n * 31) % 160)) } }

    @Test func hardCutsAreFoundAndCountedOnce() {
        let g = (0..<60).map { picture($0 / 20) }, c = Look.changes(g, fps: 10)
        #expect(c.cuts.count == 2 && c.fades.isEmpty && c.dips.isEmpty)
    }
    @Test func aSoftFadeIsNotACut() {
        let a = picture(0), b = picture(1), g = (0..<60).map { i -> [Double] in let k = min(1, max(0, Double(i - 25) / 10)); return zip(a, b).map { $0 * (1 - k) + $1 * k } }
        let c = Look.changes(g, fps: 10)
        #expect(c.cuts.isEmpty && c.fades.count == 1 && c.dips.isEmpty)
    }
    @Test func aFadeThroughBlackIsNamedAsOne() {
        let g = (0..<60).map { i -> [Double] in picture(i < 30 ? 0 : 1, light: min(1, abs(Double(i) - 30) / 5)) }
        let c = Look.changes(g, fps: 10)
        #expect(c.dips.count == 1 && c.fades.isEmpty && c.cuts.isEmpty)
    }
    @Test func wordsAppearingAreNotAChangeOfPicture() {
        let a = picture(0), under = Set(200..<330), g = (0..<60).map { i in i < 30 ? a : a.enumerated().map { under.contains($0.offset) ? 235 : $0.element } }
        #expect(Look.changes(g, fps: 10, words: g.map { _ in under }).cuts.isEmpty)
        #expect(Look.changes(g, fps: 10).cuts.count == 1)
    }
    @Test func aSteadyBeatIsMeasured() {
        var x = [Float](repeating: 0, count: 22050 * 14)
        for b in 0..<28 { let at = b * 11025; for k in 0..<900 where at + k < x.count { x[at + k] = Float(sin(Double(k) * 0.6) * exp(-Double(k) / 180)) } }
        let t = Ear.tempo(Ear.onsets(x).flux)
        #expect(t.map { abs($0 - 120) < 3 } == true)
    }
    @Test func onlyChosenTraitsAreKept() {
        var d = ReferenceDNA(); d.duration = 30; d.rhythm.shot = 1.4; d.rhythm.cuts = [1, 2, 3]
        var t = ReferenceDNA.Typography(); t.font = "Georgia"; t.size = 90; t.words = 5; d.type = t
        let words = d.style(.minimalist, keeping: [.typography]), pace = d.style(.minimalist, keeping: [.rhythm]), plain = CreativeStyle.named("Minimalist")!
        #expect(words.look.font == "Georgia" && words.shot == plain.shot && words.scenes == plain.scenes)
        #expect(pace.look.font == plain.look.font && abs(pace.shot - 1.4) < 0.01)
        #expect(d.style(.different, keeping: []).look.font != "Georgia")
    }
    @Test func everyLibraryEntryNamesItsSourceAndReferencesAreKept() throws {
        #expect(Playbook.entries.allSatisfy { !$0.sources.isEmpty && $0.sources.allSatisfy { $0.hasPrefix("https://") } })
        #expect(Playbook.entry(.conversation, .faith)?.mostEffects == 0 && Playbook.entry(.gaming, nil)?.name == "Gaming and streams")
        let home = FileManager.default.temporaryDirectory.appending(path: "pulso-lib-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: home) }
        var p = Playbook(), d = ReferenceDNA(); d.name = "One"; p.add(d); p.add(d); d.name = "Two"; p.add(d); try p.save(home)
        #expect(Playbook.load(home).saved.map(\.dna.name) == ["Two", "One"])
        try Data("broken".utf8).write(to: Playbook.file(home)); #expect(Playbook.load(home).saved.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.path).contains { $0.hasPrefix("library-damaged") })
    }
    @Test func thicknessIsReadFromTheStrokes() {
        for (font, w) in [("Avenir Next", 0.0), ("Avenir Next", 0.3), ("Avenir Next", 0.56), ("Helvetica Neue", 0.0), ("Helvetica Neue", 0.4)] {
            let lines = ["Good things come to", "people who wait", "Success is walking"].compactMap { t in Lettering.drawn(t, (font, w), size: 44).map { (text: t, shape: $0) } }
            #expect(lines.count == 3 && Lettering.weight(of: font, for: lines, otherwise: 9) == w, "\(font) \(w) read as \(Lettering.weight(of: font, for: lines, otherwise: 9)): \([-0.4, 0, 0.23, 0.3].map { v in Lettering.drawn(lines[0].text, (font, v), size: 44).map(Lettering.stroke) ?? 0 }) against \(Lettering.stroke(lines[0].shape))")
        }
    }
}
