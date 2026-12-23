import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO

/// Renders a composition. Each frame is worked out from its time alone, so preview and export always agree.
public final class Composer {
    public let composition: Composition
    private let canvas: CGRect
    private var texts: [TextPainter] = [], scenes: [Backdrop: BackdropPainter] = [:], stills: [URL: CIImage] = [:]
    private var readers: [Int: (reader: FrameReader, next: Int, last: CVPixelBuffer?)] = [:], infos: [URL: MediaInfo] = [:]

    public init(_ c: Composition) async throws {
        composition = c; canvas = CGRect(x: 0, y: 0, width: c.width, height: c.height)
        guard !c.shots.isEmpty, c.duration > 0.2 else { throw PulsoError("There is nothing to show yet. Add words, a picture or a video.") }
        texts = c.texts.map { TextPainter($0, canvas: canvas.size) }
        for s in c.shots {
            switch s.picture {
            case .image(let u): if stills[u] == nil { stills[u] = try Self.load(u, most: Double(max(c.width, c.height)) * 1.6) }
            case .video(let u, _): if infos[u] == nil { let i = try await probe(u); guard i.hasVideo else { throw PulsoError("\(u.lastPathComponent) has no picture.") }; infos[u] = i }
            case .drawn: break
            }
        }
    }

    /// Reads a picture the right way up and no larger than needed.
    static func load(_ u: URL, most: Double) throws -> CIImage {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: Int(most)] as CFDictionary)
        else { throw PulsoError("\(u.lastPathComponent) could not be opened as a picture.") }
        return CIImage(cgImage: i)
    }

    /// Where the words rest, for checks and for the preview.
    public func textBounds(_ i: Int) -> CGRect { texts[i].bounds }

    private func picture(_ k: Int, frame: Int) throws -> CIImage {
        let s = composition.shots[k], fps = Double(composition.fps), t = Double(frame) / fps - s.start, x = min(1, max(0, t / max(0.1, s.end - s.start)))
        // Slow in and out, so movement never starts or stops with a jerk.
        let e = x * x * (3 - 2 * x) * 0.5 + x * 0.5, a = s.amount
        var zoom = 1.0, shift = CGPoint.zero
        switch s.motion {
        case .still: break
        case .pushIn: zoom = 1 + 0.16 * a * e
        case .pullOut: zoom = 1 + 0.16 * a * (1 - e)
        case .panLeft: zoom = 1 + 0.12 * a; shift.x = 0.055 * a * (1 - 2 * e)
        case .panRight: zoom = 1 + 0.12 * a; shift.x = -0.055 * a * (1 - 2 * e)
        case .rise: zoom = 1 + 0.12 * a; shift.y = 0.055 * a * (1 - 2 * e)
        case .drift: zoom = 1 + 0.10 * a + 0.04 * a * e; shift = CGPoint(x: 0.03 * a * sin(e * 2.4), y: 0.02 * a * cos(e * 1.7) - 0.01)
        }
        switch s.picture {
        case .drawn(let b):
            if scenes[b] == nil { if scenes.count > 2 { scenes.removeAll() }; scenes[b] = BackdropPainter(b, size: canvas.size) }
            return scenes[b]!.image(at: max(0, t), zoom: zoom, shift: shift)
        case .image(let u): return place(stills[u]!, zoom, shift)
        case .video(let u, let from):
            if readers[k] == nil {
                let i = infos[u]!, need = max(Double(canvas.width) / Double(max(1, i.width)), Double(canvas.height) / Double(max(1, i.height))), q = min(1, need * 1.1)
                readers[k] = (try FrameReader(u, start: from, duration: s.end - s.start + s.transitionTime + 1, width: Int(Double(i.width) * q), height: Int(Double(i.height) * q), fps: fps), 0, nil)
            }
            var r = readers[k]!; let want = max(0, Int((t * fps).rounded()))
            while r.next <= want { if let b = try r.reader.next() { r.last = b }; r.next += 1 }
            readers[k] = r
            guard let b = r.last else { throw PulsoError("\(u.lastPathComponent) has no picture at \(clock(from)).") }
            return place(CIImage(cvPixelBuffer: b), zoom, shift)
        }
    }

    /// Fills the canvas. A picture of a very different shape is shown whole over a soft copy of itself, so nothing important is lost.
    private func place(_ i: CIImage, _ zoom: Double, _ shift: CGPoint) -> CIImage {
        let e = i.extent, fill = max(canvas.width / e.width, canvas.height / e.height), fit = min(canvas.width / e.width, canvas.height / e.height)
        func at(_ k: Double) -> CIImage {
            let f = CIFilter.lanczosScaleTransform(); f.inputImage = i.clampedToExtent(); f.scale = Float(k); f.aspectRatio = 1
            // Movement stays inside the picture, so an edge never shows.
            let w = e.width * k, h = e.height * k, spareX = max(0, (w - canvas.width) / 2), spareY = max(0, (h - canvas.height) / 2)
            let dx = min(spareX, max(-spareX, shift.x * canvas.width)), dy = min(spareY, max(-spareY, shift.y * canvas.height))
            let x = canvas.midX - e.midX * k + dx, y = canvas.midY - e.midY * k + dy
            return f.outputImage!.transformed(by: CGAffineTransform(translationX: x, y: y)).cropped(to: CGRect(x: e.minX * k + x, y: e.minY * k + y, width: w, height: h).intersection(canvas))
        }
        if fill / fit < 2.4 { return at(fill * zoom) }
        let back = at(fill).clampedToExtent().applyingGaussianBlur(sigma: canvas.width / 27).cropped(to: canvas).applyingFilter("CIColorControls", parameters: ["inputBrightness": -0.12])
        return at(fit * zoom).composited(over: back)
    }

    private func faded(_ i: CIImage, _ a: Double) -> CIImage { i.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: a, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: a, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: a, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: a)]) }

    /// The finished picture for one frame.
    public func image(_ frame: Int) throws -> CIImage {
        let c = composition, t = Double(frame) / Double(c.fps)
        let k = c.shots.lastIndex { $0.start <= t + 1e-6 } ?? 0, s = c.shots[k], into = t - s.start
        for j in readers.keys where j < k - 1 { readers[j] = nil }
        var img = try picture(k, frame: frame)
        if s.transition != .cut, s.transitionTime > 0, into < s.transitionTime {
            let x = into / s.transitionTime, e = x * x * (3 - 2 * x), black = CIImage(color: .black).cropped(to: canvas)
            let old = k > 0 ? try picture(k - 1, frame: frame) : black
            switch s.transition {
            case .cut: break
            case .dissolve: img = faded(img, e).composited(over: old)
            case .dip: img = x < 0.5 ? faded(old, 1 - x * 2).composited(over: black) : faded(img, x * 2 - 1).composited(over: black)
            case .slide: let d = canvas.width * (1 - e); img = img.transformed(by: CGAffineTransform(translationX: d, y: 0)).composited(over: old.transformed(by: CGAffineTransform(translationX: d - canvas.width, y: 0))).cropped(to: canvas)
            case .zoom:
                func about(_ i: CIImage, _ q: Double) -> CIImage { i.transformed(by: CGAffineTransform(translationX: canvas.midX, y: canvas.midY).scaledBy(x: q, y: q).translatedBy(x: -canvas.midX, y: -canvas.midY)).cropped(to: canvas) }
                img = faded(img, e).composited(over: about(old, 1 + e * 0.35))
            }
        }
        img = c.grade.apply(img.composited(over: CIImage(color: .black)).cropped(to: canvas), in: canvas, frame: frame)
        for (i, p) in texts.enumerated() { if let q = p.image(at: t) {
            let need = shade(i, under: img)
            if need > 0.02 { let a = min(1, (t - p.cue.start) / 0.4, (p.cue.end - t) / 0.4); img = scrim(p, need * max(0, a)).composited(over: img) }
            img = CIImage(cgImage: q).composited(over: img)
        } }
        return img.cropped(to: canvas)
    }

    /// How dark, or light, the ground behind some words must be made for them to be read. Measured once for each text, on the real picture.
    private var shades: [Int: Double] = [:]
    private func shade(_ i: Int, under img: CIImage) -> Double {
        if let s = shades[i] { return s }
        let p = texts[i], b = p.bounds.insetBy(dx: -8, dy: -8).intersection(canvas), look = p.cue.look
        guard look.backing == .none, !b.isEmpty else { shades[i] = 0; return 0 }
        var px = [UInt8](repeating: 0, count: 24 * 12 * 4)
        let small = img.cropped(to: b).transformed(by: CGAffineTransform(translationX: -b.minX, y: -b.minY)).transformed(by: CGAffineTransform(scaleX: 24 / b.width, y: 12 / b.height))
        ClipRenderer.context.render(small, toBitmap: &px, rowBytes: 96, bounds: CGRect(x: 0, y: 0, width: 24, height: 12), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        let pale = Director.light(look.color) > 0.4
        // The hardest spot counts, not the average: one bright sun hides three letters.
        let light = (0..<288).map { k in Director.light(RGBA(red: Double(px[k * 4]) / 255, green: Double(px[k * 4 + 1]) / 255, blue: Double(px[k * 4 + 2]) / 255, alpha: 1)) }.sorted(), hard = pale ? light[280] : light[7], own = Director.light(look.color)
        var a = 0.0
        while a < 0.8 { let g = pale ? hard * pow(1 - a, 2.2) : hard + (1 - hard) * a, r = (max(g, own) + 0.05) / (min(g, own) + 0.05); if r >= 3.6 { break }; a += 0.05 }
        shades[i] = a; return a
    }
    private func scrim(_ p: TextPainter, _ a: Double) -> CIImage {
        let v = Director.light(p.cue.look.color) > 0.4 ? 0.0 : 1.0, b = p.bounds, w = b.width * 0.5 + canvas.width * 0.16, h = b.height * 0.5 + canvas.width * 0.16
        let f = CIFilter.radialGradient(); f.center = .zero; f.radius0 = 208; f.radius1 = 488
        f.color0 = CIColor(red: v, green: v, blue: v, alpha: a); f.color1 = CIColor(red: v, green: v, blue: v, alpha: 0)
        guard let g = f.outputImage else { return CIImage.empty() } // words without a shade are better than no video
        return g.cropped(to: CGRect(x: -500, y: -500, width: 1000, height: 1000)).transformed(by: CGAffineTransform(translationX: b.midX, y: b.midY).scaledBy(x: w / 400, y: h / 400)).cropped(to: canvas)
    }

    /// One frame as a picture, for previews and checks.
    public func still(at t: Double) throws -> CGImage {
        guard let i = ClipRenderer.context.createCGImage(try image(min(composition.frames - 1, max(0, Int(t * Double(composition.fps))))), from: canvas) else { throw PulsoError("Out of memory while drawing") }
        return i
    }

    public static func save(_ i: CGImage, to u: URL) throws {
        guard let d = CGImageDestinationCreateWithURL(u as CFURL, "public.png" as CFString, 1, nil) else { throw PulsoError("Could not write \(u.lastPathComponent)") }
        CGImageDestinationAddImage(d, i, nil); if !CGImageDestinationFinalize(d) { throw PulsoError("Could not write \(u.lastPathComponent)") }
    }

    /// Writes to a temporary name and moves the finished file into place.
    public static func render(_ c: Composition, to out: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws {
        let tmp = FileManager.default.temporaryDirectory.appending(path: "pulso-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: tmp) }
        let video = tmp.appending(path: "v.mp4"), sound = tmp.appending(path: "a.wav"), done = tmp.appending(path: "out.mp4")
        let comp = try await Composer(c), w = try FrameWriter(video, width: c.width, height: c.height, fps: c.fps, bitrate: c.bitrate)
        for f in 0..<c.frames {
            do { try Task.checkCancellation(); try await w.add { try comp.image(f) } } catch { w.cancel(); throw error }
            if f % 10 == 0 { progress?(Double(f) / Double(c.frames) * 0.9) }
        }
        try await w.finish()
        try await Mixer.mix(c, to: sound, in: tmp)
        try await ffmpeg(["-i", video.path, "-i", sound.path, "-map", "0:v:0", "-map", "1:a:0", "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-t", String(format: "%.4f", Double(c.frames) / Double(c.fps)), "-movflags", "+faststart", done.path])
        progress?(1)
        try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: out.path) { _ = try FileManager.default.replaceItemAt(out, withItemAt: done) } else { try FileManager.default.moveItem(at: done, to: out) }
    }
}
