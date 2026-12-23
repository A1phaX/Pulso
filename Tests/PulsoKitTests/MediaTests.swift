import ImageIO
import CoreText
import Foundation
import Testing
@testable import PulsoKit

struct FakeTranscriber: Transcriber {
    final class Count: @unchecked Sendable { var n = 0 }
    let name = "fake", calls = Count()
    func transcribe(_ audio: URL, locale: String, progress: (@Sendable (Double) -> Void)?) async throws -> Transcript {
        calls.n += 1
        return transcript(speak((0..<8).map { "This is remarkable sentence number \($0) spoken now." }.joined(separator: " "), each: 0.3))
    }
}

@Suite(.serialized) final class MediaTests {
    let dir = FileManager.default.temporaryDirectory.appending(path: "pulso-tests-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: dir) }

    func source(_ name: String, seconds: Int = 4, size: String = "640x360", audio: Bool = true, _ extra: [String] = ["-c:v", "libx264", "-preset", "ultrafast"]) async throws -> URL {
        let u = dir.appending(path: name)
        try await ffmpeg(["-f", "lavfi", "-i", "testsrc2=s=\(size):r=25:d=\(seconds)"] + (audio ? ["-f", "lavfi", "-i", "sine=f=300:d=\(seconds)"] : []) + ["-pix_fmt", "yuv420p"] + extra + [u.path])
        return u
    }
    /// A flash and a beep at 12 s must still happen together, and earlier by exactly what was left out.
    @Test func leavingPartsOutKeepsSoundWithPicture() async throws {
        let u = dir.appending(path: "marker.mp4"), out = dir.appending(path: "tight.mp4")
        try await ffmpeg(["-f", "lavfi", "-i", "color=c=0x404040:s=640x360:r=30:d=16,drawbox=c=white:t=fill:enable='between(t,12,12.4)'", "-f", "lavfi", "-i", "sine=f=800:d=16,volume='if(between(t,12,12.4),1,0.002)':eval=frame", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-preset", "ultrafast", u.path])
        let job = RenderJob(source: u, info: try await probe(u), start: 1, end: 15, words: [Word("Now", 12, 12.4)], settings: ExportSettings(), skips: [2.013...6.02, 8...10.517])
        _ = try await ClipRenderer.render(job, to: out)
        let m = try await probe(out, countFrames: true), at = job.clipTime(12)
        #expect(m.frames == Int((job.duration * 30).rounded()) && abs(job.duration - 7.47) < 0.07 && abs(m.audioDuration - m.videoDuration) < 0.08)
        #expect(abs(at - (11 - 4.007 - 2.517)) < 0.07) // cuts land on whole frames
        let r = try FrameReader(out, start: 0, duration: 8, width: 64, height: 112, fps: 30); var flash: Double?, n = 0
        while let b = try r.next() { let g = lumaGrid(b, columns: 8, rows: 8); if flash == nil, g.reduce(0, +) / 64 > 180 { flash = Double(n) / 30 }; n += 1 }
        #expect(abs(try #require(flash) - at) < 0.035)
        let e = try await run(.ffmpeg, ["-hide_banner", "-nostdin", "-i", out.path, "-map", "0:a", "-af", "silencedetect=n=-25dB:d=1", "-f", "null", "-"]).err
        let beep = e.range(of: "silence_end: ").flatMap { Double(e[$0.upperBound...].split(whereSeparator: \.isWhitespace).first ?? "") }
        #expect(abs(try #require(beep) - at) < 0.04)
    }
    func export(_ u: URL, _ change: (inout ExportSettings) -> Void = { _ in }) async throws -> QualityReport {
        var s = ExportSettings(); change(&s)
        let job = RenderJob(source: u, info: try await probe(u), start: 0.5, end: 2.5, words: speak("Quick caption words appear here.", from: 0.6), settings: s), out = dir.appending(path: "\(UUID().uuidString).mp4")
        _ = try await ClipRenderer.render(job, to: out)
        return try await QualityCheck.run(out, job: job, transcriber: nil, locale: "en-US")
    }
    func check(_ r: QualityReport) { for c in r.checks where c.name != "Loudness" { #expect(c.passed, "\(c.name): \(c.detail)") } }

    @Test(arguments: AspectRatio.allCases) func exportsEveryAspect(_ a: AspectRatio) async throws { check(try await export(source("a.mp4")) { $0.aspect = a }) }
    @Test(arguments: FramingMode.allCases) func exportsEveryFraming(_ f: FramingMode) async throws { check(try await export(source("a.mp4")) { $0.framing = f }) }
    @Test(arguments: ["a.mkv", "a.mov", "a.webm"]) func readsOtherContainers(_ n: String) async throws {
        check(try await export(source(n, n.hasSuffix("webm") ? ["-c:v", "libvpx-vp9", "-cpu-used", "8", "-deadline", "realtime", "-c:a", "libopus"] : ["-c:v", "libx264", "-preset", "ultrafast"])))
    }
    @Test func readsVerticalAndSilentSources() async throws { check(try await export(source("v.mp4", size: "360x640", audio: false))) }
    @Test func rotatedPhoneVideoReportsDisplaySize() async throws {
        let a = try await source("a.mp4"), r = dir.appending(path: "r.mp4")
        try await ffmpeg(["-display_rotation", "90", "-i", a.path, "-c", "copy", r.path])
        let m = try await probe(r); #expect(m.width == 360 && m.height == 640); check(try await export(r))
    }
    @Test func findsFadesToBlack() async throws {
        let u = dir.appending(path: "fade.mp4")
        try await ffmpeg(["-f", "lavfi", "-i", "testsrc2=s=320x180:r=30:d=6", "-vf", "drawbox=c=black:t=fill:enable='between(t,3,4)'", "-pix_fmt", "yuv420p", u.path])
        let b = try await blackSections(u, start: 1, duration: 5)
        #expect(b.count == 1 && abs(b[0].lowerBound - 3) < 0.2 && abs(b[0].upperBound - 4) < 0.2)
    }
    @Test func aBigResultIsNeverCutOff() async throws { // VICTORY and DEFEAT lost their first and last letters
        let card = dir.appending(path: "card.png"), u = dir.appending(path: "result.mp4")
        let g = CGContext(data: nil, width: 1280, height: 720, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.setFillColor(CGColor(red: 0.1, green: 0.15, blue: 0.3, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: 1280, height: 720))
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: "VICTORY", attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica-Bold" as CFString, 170, nil), .init(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1)]))
        g.textPosition = CGPoint(x: (1280 - CTLineGetTypographicBounds(l, nil, nil, nil)) / 2, y: 300); CTLineDraw(l, g)
        let d = CGImageDestinationCreateWithURL(card as CFURL, "public.png" as CFString, 1, nil)!; CGImageDestinationAddImage(d, g.makeImage()!, nil); #expect(CGImageDestinationFinalize(d))
        try await ffmpeg(["-f", "lavfi", "-i", "color=c=0x203040:s=1280x720:r=30:d=8", "-i", card.path, "-filter_complex", "[0][1]overlay=enable='between(t,4,6)'", "-pix_fmt", "yuv420p", u.path])
        var job = RenderJob(source: u, info: try await probe(u), start: 1, end: 8, words: [], settings: ExportSettings()); job.results = [4...6]
        let wide = try ClipRenderer.wideShots(job, crop: 0.316, cuts: [])
        try #require(wide.count == 1)
        #expect(abs(Double(wide[0].lowerBound) / 30 - 3) < 0.35 && abs(Double(wide[0].upperBound) / 30 - 5) < 0.45)
        #expect(try ClipRenderer.wideShots(job, crop: 1, cuts: []).isEmpty) // a landscape export already shows all of it
    }
    @Test func stoppingEarlyLeavesNoProgramBehind() async throws { // 30 were found after exporting five clips
        let u = dir.appending(path: "early.mp4")
        try await ffmpeg(["-f", "lavfi", "-i", "testsrc2=s=1280x720:r=30:d=8", "-pix_fmt", "yuv420p", u.path])
        var ids: [Int32] = []
        for _ in 0..<5 { let r = try FrameReader(u, start: 0, duration: 8, width: 1280, height: 720, fps: 30); _ = try r.next(); ids.append(r.processID) }
        for _ in 0..<50 where ids.contains(where: { kill($0, 0) == 0 }) { try await Task.sleep(for: .milliseconds(100)) }
        #expect(ids.filter { kill($0, 0) == 0 }.isEmpty)
    }
    @Test func aBlackLastFrameIsReported() async throws { // one such clip passed every check before
        let u = dir.appending(path: "end.mp4")
        try await ffmpeg(["-f", "lavfi", "-i", "testsrc2=s=640x360:r=30:d=6", "-f", "lavfi", "-i", "sine=f=300:d=6", "-vf", "drawbox=c=black:t=fill:enable='gte(t,3)'", "-pix_fmt", "yuv420p", u.path])
        func last(_ end: Double) async throws -> Bool {
            let job = RenderJob(source: u, info: try await probe(u), start: 1, end: end, words: [], settings: ExportSettings()), out = dir.appending(path: "\(UUID().uuidString).mp4")
            _ = try await ClipRenderer.render(job, to: out)
            return try #require(try await QualityCheck.run(out, job: job, transcriber: nil, locale: "en-US").checks.first { $0.name == "First and last frame" }).passed
        }
        #expect(try await last(2.9)); #expect(try await !last(3.15))
    }
    @Test func rejectsMissingAndBrokenFiles() async throws {
        await #expect(throws: PulsoError.self) { try await probe(self.dir.appending(path: "none.mp4")) }
        let bad = dir.appending(path: "bad.mp4"); try Data("not a video".utf8).write(to: bad)
        await #expect(throws: PulsoError.self) { try await probe(bad) }
    }
    @Test func clipPastTheEndFailsWithoutLeavingAFile() async throws {
        let u = try await source("a.mp4"), out = dir.appending(path: "late.mp4")
        await #expect(throws: PulsoError.self) { _ = try await ClipRenderer.render(RenderJob(source: u, info: try await probe(u), start: 2, end: 9, words: [], settings: ExportSettings()), to: out) }
        #expect(!FileManager.default.fileExists(atPath: out.path))
    }
    @Test func cancellingStopsTheChildProcess() async throws {
        let t = Task { try await ffmpeg(["-re", "-f", "lavfi", "-i", "testsrc2=d=60", "-f", "null", "-"]) }, began = Date()
        try await Task.sleep(for: .milliseconds(400)); t.cancel()
        await #expect(throws: CancellationError.self) { try await t.value }
        #expect(Date().timeIntervalSince(began) < 5)
    }
    @Test func finishedStagesAreNotRepeated() async throws {
        let u = try await source("a.mp4", seconds: 20), store = try Store(home: dir.appending(path: "home")), fake = FakeTranscriber()
        var p = HighlightPreferences(); p.target = 15; p.count = 1
        let pipe = Pipeline(store: store, transcriber: fake, model: nil), a = try await pipe.analyze(u, preferences: p)
        #expect(!a.outcome.candidates.isEmpty)
        _ = try await Pipeline(store: Store(home: dir.appending(path: "home")), transcriber: fake, model: nil).analyze(u, preferences: p)
        #expect(fake.calls.n == 1)
        // A reopened library shows the finished clips without doing any work, even under other settings.
        let reopened = try Store(home: dir.appending(path: "home")), saved = try #require(try Pipeline(store: reopened, transcriber: fake, model: nil).saved(reopened.projects()[0]))
        #expect(saved.outcome.candidates.map(\.id) == a.outcome.candidates.map(\.id) && fake.calls.n == 1)
        p.count = 2; _ = try await pipe.analyze(u, preferences: p) // new preferences reuse the transcript
        #expect(fake.calls.n == 1); #expect(try store.projects().count == 1)
        let first = try await pipe.export(a, clips: a.outcome.candidates, settings: ExportSettings(), to: dir.appending(path: "out"))
        let stamp = try FileManager.default.attributesOfItem(atPath: first[0].video.path)[.modificationDate] as? Date
        let again = try await pipe.export(a, clips: a.outcome.candidates, settings: ExportSettings(), to: dir.appending(path: "out"))
        #expect(try FileManager.default.attributesOfItem(atPath: again[0].video.path)[.modificationDate] as? Date == stamp)
    }
}
