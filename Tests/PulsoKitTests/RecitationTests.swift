import CoreGraphics
import Foundation
import Testing
@testable import PulsoKit

struct RecitationTests {
    @Test func titlesOfRecitations() {
        for t in ["Surah Ar-Rahman - Mishary Rashid Alafasy", "Beautiful Quran recitation", "سورة الكهف كاملة", "Taraweeh 2026 night 3"] { #expect(Recitation.names(t), "\(t)") }
        for t in ["Tafsir of Surah Yusuf", "The story of Surah Al-Kahf explained", "Poem recitation contest", "PROP HUNT FUNNY MOMENTS!!", "What the Quran says about patience"] { #expect(!Recitation.names(t), "\(t)") }
        #expect(!Recitation.applies("Surah Ar-Rahman", .conversation) && Recitation.applies("My video", .recitation))
    }
    /// Phrases of 9 s with a breath after each, and a long rest after every third.
    func sound(_ n: Int) -> Signals {
        var l: [Float] = []; for i in 0..<n { l += [Float](repeating: -18, count: 90); l += [Float](repeating: -52, count: i % 3 == 2 ? 24 : 7) }
        return Signals(loudness: l, events: [])
    }
    @Test func clipsBeginAndEndInPauses() {
        let s = sound(30), d = Double(s.loudness.count) * 0.1, o = Recitation.find(s, duration: d, title: "Surah Yasin", HighlightPreferences()), p = Recitation.pauses(s)
        #expect(!o.candidates.isEmpty && o.candidates.count <= 5 && o.focus == .recitation)
        for c in o.candidates {
            for t in [c.start, c.end] { #expect(t < 0.01 || t > d - 0.01 || p.contains { $0.start - 0.01 <= t && t <= $0.end + 0.01 }) }
            #expect(c.duration >= 20 && c.duration <= 67.5 && !c.concerns.isEmpty)
        }
        let r = o.candidates.sorted { $0.start < $1.start }; #expect(zip(r, r.dropFirst()).allSatisfy { $0.end <= $1.start + 0.01 })
    }
    @Test func nothingIsAddedOrCut() {
        var s = ExportSettings(); s.tighten = true; s.effects = true; s.music = .energetic; s.extras.trims = true; s.extras.clean = 1; s.suit(.recitation, .faith)
        #expect(!s.captions && !s.tighten && !s.effects && s.music == nil && !s.extras.trims && s.extras.clean == 0)
        for v in Variation.all { let x = v.settings(s, for: .recitation); #expect(x.music == nil && !x.tighten && !x.effects && !x.captions, "\(v.name)") }
    }
    @Test func arabicCaptionsBeginOnTheRight() throws {
        func ink(_ w: [String], _ t: Double) throws -> (CGFloat, CGFloat) {
            var st = CaptionStyle.preset("Bold Pop")!; st.highlight = .reveal; st.animation = .none
            let r = CaptionRenderer(words: w.enumerated().map { Word($1, Double($0), Double($0) + 0.9) }, style: st, canvas: CGSize(width: 1080, height: 1920)), i = try #require(r.image(at: t)), n = i.width * i.height * 4
            var px = [UInt8](repeating: 0, count: n); CGContext(data: &px, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
            let xs = stride(from: 3, to: n, by: 4).filter { px[$0] > 60 }.map { ($0 / 4) % i.width }; return (CGFloat(xs.min()!), CGFloat(xs.max()!))
        }
        #expect(try ink(["مرحبا", "بكم"], 0.6).0 > 540 - 60) // only the first word shows, and it stands on the right
        #expect(try ink(["hello", "you"], 0.6).1 < 540 + 120)
    }
    @Test func sitesAreCountedOnce() {
        for l in ["https://youtu.be/abc", "https://www.youtube.com/watch?v=abc", "https://m.youtube.com/watch?v=abc"] { #expect(RemoteSource.site(l) == "youtube.com") }
        #expect(RemoteSource.site("https://notyoutube.com/x") == "notyoutube.com" && RemoteSource.isLimit(RemoteSource.limited("https://youtu.be/a", until: Date()).message))
    }
}
