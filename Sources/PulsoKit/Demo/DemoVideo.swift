import AVFoundation
import CoreGraphics
import Foundation

/// A synthetic two-person podcast: system voices, drawn faces with moving mouths, and camera cuts.
/// `planted` marks the parts written to be worth clipping, so highlight quality can be measured.
public enum DemoVideo {
    public struct Line: Codable, Sendable { public var speaker: Int; public var text: String; public var moment: String?; public var banner: String? = nil }
    public struct Planted: Codable, Sendable { public var name: String; public var start: Double, end: Double }

    static let script: [Line] = {
        func l(_ s: Int, _ t: String, _ m: String? = nil) -> Line { Line(speaker: s, text: t, moment: m) }
        return [
            l(0, "Hello everyone and welcome back to the show. Today is Tuesday and it is a little cloudy outside."),
            l(1, "Thanks for having me. The traffic was fine. I parked near the building and took the stairs."),
            l(0, "Good. Before we start, a quick reminder that the newsletter goes out on Fridays, and the old episodes are on the website."),
            l(1, "Yes, I think I am subscribed to that. I usually read it in the afternoon."),
            l(0, "So let us talk about the bakery. What is the worst mistake you ever made there?", "wedding cake"),
            l(1, "Honestly, I never told anyone this. On our second day I delivered a wedding cake to the wrong wedding.", "wedding cake"),
            l(0, "Wait, what? The wrong wedding? Did nobody notice?", "wedding cake"),
            l(1, "Nobody noticed! They cut it, they ate it, and the groom cried and said it was the best cake of his life. Meanwhile the real couple was across town with no cake at all.", "wedding cake"),
            l(0, "That is unbelievable. So what did you do?", "wedding cake"),
            l(1, "I drove to a supermarket, bought eleven cheesecakes, stacked them, and covered everything in flowers. The bride still sends me a card every year, asking for the recipe.", "wedding cake"),
            l(0, "Okay. Moving on, can you describe the layout of the shop for the listeners?"),
            l(1, "Sure. There is a counter on the left. There are some shelves on the right. The door is at the front, and there is a small storage room at the back."),
            l(0, "And the opening hours are the same as before?"),
            l(1, "Yes, we open at eight and we close at five. On Sundays we close at two. The phone number is on the website."),
            l(0, "Right. And you use the same supplier for the boxes and the paper bags?"),
            l(1, "We do. They come on Mondays. Sometimes they come on Wednesdays. It depends on the schedule."),
            l(0, "People say you should follow your passion. Do you agree with that?", "passion advice"),
            l(1, "No. I think it is terrible advice, and it nearly ruined me. I loved baking, so I ignored the numbers for two years, and I lost my entire savings.", "passion advice"),
            l(0, "Your entire savings? Everything?", "passion advice"),
            l(1, "Everything. I was sleeping in the storage room. What saved me was not passion. It was a spreadsheet. I found out that one single product, the plain bread roll, was paying for the whole shop.", "passion advice"),
            l(1, "So here is the truth. Passion gets you started, but boredom tells you what actually works. If you can love the boring part, nobody can beat you.", "passion advice"),
            l(0, "Let me check my notes for a second. We had a question about parking, but I think you covered that already."),
            l(1, "I did, yes. There is parking near the building. It is free after six."),
            l(0, "Good. And the shelves, are those wood or metal?"),
            l(1, "They are wood. We painted them last spring. They are a light colour, somewhere between white and grey."),
            l(0, "Is it true that you were robbed once?", "polite robber"),
            l(1, "Yes, and it was the strangest night of my life. A man walked in with a mask and shouted, give me everything! So I was terrified, and I handed him a tray of cinnamon rolls.", "polite robber"),
            l(0, "You gave the robber cinnamon rolls?", "polite robber"),
            l(1, "It was all I had in my hands! He took one bite, sat down on the floor, and started crying. He said his grandmother used to make them exactly like that.", "polite robber"),
            l(1, "We talked for two hours. He apologised, he washed the dishes, and he left. And three years later, he came back and asked me for a job. He is my head baker today.", "polite robber"),
            l(0, "That is an amazing story. Well, we are almost out of time. Is there anything else on the calendar?"),
            l(1, "Not really. We have a delivery on Thursday, and I need to order more napkins."),
            l(0, "Thank you for coming in. The next episode is in two weeks. Goodbye everyone."),
            l(1, "Thank you. Goodbye."),
        ]
    }()

    @discardableResult
    public static func make(at url: URL, scenario: Scenario? = nil, progress: (@Sendable (Double) -> Void)? = nil) async throws -> [Planted] {
        let tmp = FileManager.default.temporaryDirectory.appending(path: "pulso-demo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: tmp) }
        let rate = 22050.0; var audio: [Float] = [], turns: [(Int, Double, Double)] = [], planted: [Planted] = []
        let script = scenario?.script ?? script
        for (i, l) in script.enumerated() {
            try Task.checkCancellation()
            let f = tmp.appending(path: "\(i).wav"), p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
            p.arguments = ["-v", l.speaker == 0 ? "Samantha" : "Daniel", "-r", l.moment == nil ? "185" : "200", "-o", f.path, "--data-format=LEF32@22050", l.text]
            try p.run(); p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw PulsoError("macOS could not generate the demo voices") }
            let af = try AVAudioFile(forReading: f), b = AVAudioPCMBuffer(pcmFormat: af.processingFormat, frameCapacity: AVAudioFrameCount(af.length))!
            try af.read(into: b)
            let gain: Float = l.text.contains("!") ? 1.0 : 0.6, s = Double(audio.count) / rate
            audio += UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)).map { $0 * gain }
            let e = Double(audio.count) / rate; turns.append((l.speaker, s, e))
            if let m = l.moment { if planted.last?.name == m { planted[planted.count - 1].end = e } else { planted.append(Planted(name: m, start: s, end: e)) } }
            audio += [Float](repeating: 0, count: Int(rate * (l.moment == nil ? 0.55 : 0.3)))
        }
        var seed: UInt64 = 7
        for i in audio.indices { seed = seed &* 6364136223846793005 &+ 1442695040888963407; audio[i] += (Float(seed >> 40) / Float(1 << 24) - 0.5) * 0.004 } // room tone
        let wav = tmp.appending(path: "all.wav"), fmt = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        do {
            let o = try AVAudioFile(forWriting: wav, settings: fmt.settings), b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(audio.count))!
            b.frameLength = b.frameCapacity; audio.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: audio.count) }; try o.write(from: b)
        }
        try await draw(audio, rate, turns, to: tmp.appending(path: "v.mp4"), scenario: scenario, banners: script.map(\.banner), planted: planted, progress: progress)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await ffmpeg(["-i", tmp.appending(path: "v.mp4").path, "-i", wav.path, "-c:v", "copy", "-c:a", "aac", "-b:a", "160k", url.path])
        try JSONEncoder().encode(planted).write(to: url.deletingPathExtension().appendingPathExtension("planted.json"))
        return planted
    }

    private static func draw(_ audio: [Float], _ rate: Double, _ turns: [(Int, Double, Double)], to url: URL, scenario: Scenario?, banners: [String?], planted: [Planted], progress: (@Sendable (Double) -> Void)?) async throws {
        let W = 1280, H = 720, fps = 30, total = Int(Double(audio.count) / rate * Double(fps))
        let w = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 4_000_000]])
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H, kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]])
        w.add(input); guard w.startWriting() else { throw w.error ?? PulsoError("Could not write the demo video") }
        w.startSession(atSourceTime: .zero)
        for f in 0..<total {
            try Task.checkCancellation()
            let t = Double(f) / Double(fps), i = turns.lastIndex { $0.1 <= t } ?? 0, talking = t < turns[i].2 ? turns[i].0 : -1
            let a = Int(t * rate), seg = audio[max(0, a - 400)..<min(audio.count, a + 400)], level = min(1, Double((seg.reduce(0) { $0 + $1 * $1 } / Float(max(1, seg.count))).squareRoot()) * 7)
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            var pb: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, ad.pixelBufferPool!, &pb); let b = pb!
            CVPixelBufferLockBaseAddress(b, [])
            let c = CGContext(data: CVPixelBufferGetBaseAddress(b), width: W, height: H, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            func person(_ who: Int, _ x: Double, _ y: Double, _ k: Double) { face(c, who, x + sin(t * 0.7 + Double(who) * 2) * 10 * k, y + sin(t * 1.1 + Double(who)) * 5 * k, k, mouth: talking == who ? level : 0, blink: Int(t * 30 + Double(who) * 40) % 110 < 4) }
            // Every third turn is a close-up; the rest is a wide shot of both people.
            if i % 3 == 2 {
                room(c, W, H, close: true); person(turns[i].0, turns[i].0 == 0 ? 520 : 780, 370, 1.7)
            } else { room(c, W, H, close: false); person(0, 290, 380, 1); person(1, 990, 380, 1) }
            if let scenario, let m = planted.first, t >= m.start, t < m.end {
                if scenario.drawsActivity, i % 3 != 2 { scenario.paint(c, Double(W), Double(H), t, inside: (t - m.start) / (m.end - m.start)) }
                if let text = banners[i], t > turns[i].2 - 2.5 || turns[i].2 - turns[i].1 < 5 { // results appear as they happen
                    let l = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName("Futura-Bold" as CFString, 96, nil), .init(kCTForegroundColorAttributeName as String): rgb(0xFFFFFF)]))
                    let w = CTLineGetTypographicBounds(l, nil, nil, nil); c.setFillColor(rgb(0x14141C, 0.8)); c.fill(CGRect(x: Double(W) / 2 - w / 2 - 40, y: 545, width: w + 80, height: 130)); c.textPosition = CGPoint(x: Double(W) / 2 - w / 2, y: 575); CTLineDraw(l, c)
                }
            }
            CVPixelBufferUnlockBaseAddress(b, [])
            ad.append(b, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps)))
            if f % 60 == 0 { progress?(Double(f) / Double(total)) }
        }
        input.markAsFinished(); await w.finishWriting()
        if w.status != .completed { throw w.error ?? PulsoError("Could not write the demo video") }
    }

    private static func rgb(_ h: UInt32, _ a: Double = 1) -> CGColor { let x = RGBA(h, a); return CGColor(srgbRed: x.r, green: x.g, blue: x.b, alpha: x.a) }
    private static func room(_ c: CGContext, _ W: Int, _ H: Int, close: Bool) {
        let g = CGGradient(colorsSpace: nil, colors: [rgb(close ? 0x5B4A6E : 0x3C5A6B), rgb(close ? 0x241C30 : 0x17252E)] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(g, start: CGPoint(x: 0, y: H), end: .zero, options: [])
        c.setFillColor(rgb(0xD9A15B, 0.35)); for i in 0..<5 { c.fill(CGRect(x: 120 + i * 230, y: close ? 610 : 560, width: 90, height: 60)) }
        if !close { c.setFillColor(rgb(0x6A4630)); c.fill(CGRect(x: 0, y: 0, width: W, height: 130)) }
    }
    private static func face(_ c: CGContext, _ who: Int, _ x: Double, _ y: Double, _ k: Double, mouth: Double, blink: Bool) {
        c.saveGState(); c.translateBy(x: x, y: y); c.scaleBy(x: k, y: k)
        let skin: (UInt32, UInt32) = who == 0 ? (0xF0C3A0, 0xB97F5E) : (0xC98F68, 0x84553A), hair: UInt32 = who == 0 ? 0x5A2E1A : 0x15110F
        func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ col: CGColor) { c.setFillColor(col); c.fillEllipse(in: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)) }
        c.setFillColor(rgb(who == 0 ? 0xB4443C : 0x2F5D8C)); c.addPath(CGPath(roundedRect: CGRect(x: -150, y: -330, width: 300, height: 190), cornerWidth: 80, cornerHeight: 80, transform: nil)); c.fillPath()
        c.setFillColor(rgb(skin.1)); c.fill(CGRect(x: -36, y: -165, width: 72, height: 80))
        if who == 0 { oval(0, 0, 225, 290, rgb(hair)) } else { oval(0, 40, 200, 220, rgb(hair)) }
        c.saveGState(); c.addEllipse(in: CGRect(x: -86, y: -122, width: 172, height: 230)); c.clip()
        c.drawRadialGradient(CGGradient(colorsSpace: nil, colors: [rgb(skin.0), rgb(skin.0), rgb(skin.1)] as CFArray, locations: [0, 0.45, 1])!, startCenter: CGPoint(x: -15, y: 15), startRadius: 0, endCenter: .zero, endRadius: 135, options: .drawsAfterEndLocation)
        oval(0, 128, 210, 90, rgb(hair)); c.restoreGState()
        for s in [-1.0, 1.0] {
            oval(s * 36, 14, 46, 26, rgb(skin.1, 0.55))
            if blink { c.setFillColor(rgb(0x3A2418)); c.fill(CGRect(x: s * 36 - 17, y: 11, width: 34, height: 3)) }
            else { oval(s * 36, 12, 36, 18, rgb(0xFFFFFF)); oval(s * 36, 12, 16, 17, rgb(0x3B2A1E)); oval(s * 36 + 3, 15, 4, 4, rgb(0xFFFFFF)); c.setStrokeColor(rgb(0x2A1810)); c.setLineWidth(3); c.addArc(center: CGPoint(x: s * 36, y: 4), radius: 21, startAngle: .pi * 0.18, endAngle: .pi * 0.82, clockwise: false); c.strokePath() }
            c.setStrokeColor(rgb(hair)); c.setLineWidth(7); c.setLineCap(.round); c.move(to: CGPoint(x: s * 18, y: 36)); c.addQuadCurve(to: CGPoint(x: s * 56, y: 33), control: CGPoint(x: s * 38, y: 47)); c.strokePath()
        }
        c.setStrokeColor(rgb(skin.1)); c.setLineWidth(4); c.move(to: CGPoint(x: -5, y: 10)); c.addQuadCurve(to: CGPoint(x: -14, y: -30), control: CGPoint(x: -8, y: -12)); c.addQuadCurve(to: CGPoint(x: 14, y: -30), control: CGPoint(x: 0, y: -42)); c.strokePath()
        let o = mouth * 30
        oval(0, -66, 62, 18 + o, rgb(0xA8453F)); if o > 2 { oval(0, -66, 46, o, rgb(0x3A0F10)) } else { c.setFillColor(rgb(0x6A2422)); c.fill(CGRect(x: -27, y: -67, width: 54, height: 2.5)) }
        c.restoreGState()
    }
}
