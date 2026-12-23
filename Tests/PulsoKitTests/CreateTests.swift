import CoreImage
import Foundation
import Testing
@testable import PulsoKit

@Suite(.serialized) final class CreateTests {
    let dir = FileManager.default.temporaryDirectory.appending(path: "pulso-create-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: dir) }
    func brief(_ w: String, _ f: (inout Brief) -> Void = { _ in }) -> Brief { var b = Brief(); b.words = w; f(&b); return b }

    @Test func wordsAreNeverChanged() {
        let t = "Discipline is choosing between what you want now and what you want most. Verily, with hardship comes ease; so keep going, even when nobody is watching you do the quiet work that matters."
        for most in [3, 5, 7, 9, 12] {
            let p = Director.phrases(t, most: most)
            #expect(p.joined(separator: " ") == t && p.allSatisfy { $0.split(separator: " ").count <= most })
        }
        #expect(Director.phrases("Discipline is choosing between what you want now and what you want most.", most: 7) == ["Discipline is choosing", "between what you want now", "and what you want most."] || Director.phrases("Discipline is choosing between what you want now and what you want most.", most: 7).allSatisfy { !$0.hasSuffix("what") && !$0.hasSuffix("between") })
        #expect(Director.phrases("إن مع العسر يسرا", most: 9) == ["إن مع العسر يسرا"])
    }
    @Test func devotionalWordsStayCalmAndSilent() async throws {
        let b = brief("Verily, with hardship comes ease.") { $0.source = "Quran 94:6" }, r = await Director.read(b, model: nil), c = try await Director.compose(b, reading: r)
        #expect(r.sacred && c.style == "Reverent" && c.sound.isSilent && c.notes.count == 1 && c.texts.last?.text == "Quran 94:6")
        let asked = try await Director.compose(brief("Verily, with hardship comes ease.") { $0.source = "Quran 94:6"; $0.music = .mood(.ambient) }, reading: r)
        #expect(asked.sound.music == .ambient && asked.sound.effects.isEmpty)
    }
    @Test func stylesDifferInMoreThanColour() async throws {
        let b = brief("Small steps every single day become the distance nobody else was willing to walk."); var seen = Set<String>()
        for s in CreativeStyle.all { let c = try await Director.compose(b, reading: .init(), style: s); seen.insert("\(c.texts.count) \(c.texts[0].look.font) \(c.texts[0].look.animation) \(c.shots.count) \(c.shots.last!.transition)")
            #expect(c.shots.first!.start == 0 && zip(c.shots, c.shots.dropFirst()).allSatisfy { abs($0.end - $1.start) < 0.001 } && c.texts.allSatisfy { $0.end <= c.duration + 0.01 && $0.end - $0.start >= 0.5 }) }
        #expect(seen.count == CreativeStyle.all.count)
    }
    @Test func longerWordsAreNotSqueezedIntoTooLittleTime() async throws {
        let c = try await Director.compose(brief(Array(repeating: "Keep walking even when the road is long.", count: 6).joined(separator: " ")) { $0.duration = 5 }, reading: .init())
        #expect(c.duration > 12 && c.notes.contains { $0.contains("more time") })
    }
    @Test func wordsStayInsideAndReadable() async throws {
        for (t, a) in [("Supercalifragilisticexpialidocious counterrevolutionaries", AspectRatio.vertical), ("إن مع العسر يسرا فإن مع العسر يسرا", .square), ("One", .landscape)] { for s in CreativeStyle.all {
            var b = brief(t); b.aspect = a; let c = try await Director.compose(b, reading: .init(), style: s), size = CGSize(width: c.width, height: c.height)
            for q in c.texts { let r = TextPainter(q, canvas: size).bounds; #expect(CGRect(origin: .zero, size: size).insetBy(dx: 20, dy: 20).contains(r), "\(s.name) \(a)") }
        } }
    }
    @Test func musicIsTheSameEveryTimeAndNeverClips() {
        for m in MusicMood.allCases {
            let a = Score.samples(m, duration: 1.2), peak = a.left.map(abs).max()!, rms = (a.left.reduce(0) { $0 + $1 * $1 } / Float(a.left.count)).squareRoot()
            #expect(peak < 0.95 && rms > 0.02 && a.left.allSatisfy(\.isFinite), "\(m)")
        }
        #expect(Score.samples(.gaming, duration: 0.5, seed: 3).left == Score.samples(.gaming, duration: 0.5, seed: 3).left)
        #expect(Score.samples(.gaming, duration: 0.5, seed: 3).left != Score.samples(.gaming, duration: 0.5, seed: 4).left)
    }
    @Test func finishedVideoHasTheRightShapeLengthAndSound() async throws {
        let pic = dir.appending(path: "p.png"), vid = dir.appending(path: "v.mp4"), out = dir.appending(path: "out.mp4")
        try await ffmpeg(["-f", "lavfi", "-i", "color=c=0x3366aa:s=800x600", "-frames:v", "1", pic.path])
        try await ffmpeg(["-f", "lavfi", "-i", "testsrc2=s=640x360:r=25:d=4", "-f", "lavfi", "-i", "sine=f=300:d=4", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-preset", "ultrafast", vid.path])
        var c = try await Director.compose(brief("Keep going.") { $0.pictures = [pic]; $0.videos = [vid]; $0.duration = 3 }, reading: .init()); c.width = 270; c.height = 480; c.bitrate = 1_000_000
        try await Composer.render(c, to: out)
        let m = try await probe(out, countFrames: true)
        #expect(m.width == 270 && m.height == 480 && m.frames == c.frames && m.hasAudio && abs(m.audioDuration - m.videoDuration) < 0.08)
    }
    @Test func coloursChangeThePictureAndNaturalDoesNot() {
        let r = CGRect(x: 0, y: 0, width: 32, height: 32), i = CIImage(color: CIColor(red: 0.6, green: 0.4, blue: 0.3)).cropped(to: r)
        func px(_ i: CIImage) -> [UInt8] { var p = [UInt8](repeating: 0, count: 4); ClipRenderer.context.render(i, toBitmap: &p, rowBytes: 4, bounds: CGRect(x: 16, y: 16, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!); return p }
        let base = px(i); #expect(px(Grade.natural.apply(i, in: r, frame: 0)) == base)
        #expect(Set(Grade.presets.map { px($0.apply(i, in: r, frame: 0)) }).count >= Grade.presets.count - 1)
        let bw = px(Grade.preset("Black and white")!.apply(i, in: r, frame: 0)); #expect(abs(Int(bw[0]) - Int(bw[2])) < 4)
        let warm = px(Grade.preset("Warm")!.apply(i, in: r, frame: 0)), cool = px(Grade.preset("Cool")!.apply(i, in: r, frame: 0)); #expect(Int(warm[0]) - Int(warm[2]) > Int(cool[0]) - Int(cool[2]))
    }
}
