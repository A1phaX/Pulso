import CoreImage
import CoreVideo
import Foundation
import ImageIO
import Vision

/// A cover picture: the clip's best-looking moment, framed like the clip, with a few words on it.
public enum Cover {
    /// Sharp, well lit, with a clear and lively face when there is one.
    static func score(_ b: CVPixelBuffer) throws -> Double {
        let g = lumaGrid(b), mean = g.reduce(0, +) / Double(max(1, g.count)), spread = (g.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(max(1, g.count))).squareRoot()
        var s = min(30, spread * 0.6) - (mean < 40 || mean > 220 ? 25 : 0) + min(25, sharpness(b) * 2.2)
        let r = VNDetectFaceCaptureQualityRequest(); try VNImageRequestHandler(cvPixelBuffer: b, options: [:]).ask([r])
        if let f = (r.results ?? []).max(by: { $0.boundingBox.width < $1.boundingBox.width }), f.boundingBox.width > 0.04 { s += 14 + min(26, f.boundingBox.width * 150) + Double(f.faceCaptureQuality ?? 0) * 45 }
        return s
    }
    /// How strongly neighbouring points differ, on average. Blurred frames score low.
    static func sharpness(_ b: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard CVPixelBufferIsPlanar(b), let base = CVPixelBufferGetBaseAddressOfPlane(b, 0) else { return 0 }
        let p = base.assumingMemoryBound(to: UInt8.self), k = CVPixelBufferGetBytesPerRowOfPlane(b, 0), w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b); var sum = 0, n = 0
        for y in stride(from: 1, to: h - 1, by: 3) { for x in stride(from: 1, to: w - 1, by: 3) { let c = Int(p[y * k + x]); sum += abs(4 * c - Int(p[y * k + x - 1]) - Int(p[y * k + x + 1]) - Int(p[(y - 1) * k + x]) - Int(p[(y + 1) * k + x])); n += 1 } }
        return n > 0 ? Double(sum) / Double(n) : 0
    }
    public static func make(_ job: RenderJob, words: String, to file: URL, moments: Int = 26) async throws {
        let s = job.settings, w = min(960, job.info.width), h = job.info.height * w / max(1, job.info.width), step = max(0.25, job.span / Double(moments))
        let reader = try FrameReader(job.source, start: job.start + min(0.4, job.span * 0.05), duration: job.span, width: w, height: h, fps: 1 / step)
        var best = (score: -1e9, at: job.start + job.span / 2), t = job.start + min(0.4, job.span * 0.05)
        while t < job.end, let b = try reader.next() { try Task.checkCancellation(); let v = try autoreleasepool { try score(b) }; if v > best.score { best = (v, t) }; t += step }
        // The pass above looks at frames far apart. Around the best one, every frame counts, because the next may already be blurred.
        var chosen: CVPixelBuffer?, top = -1e9; let from = max(job.start, best.at - step * 0.6); var near = from
        let close = try FrameReader(job.source, start: from, duration: min(job.end - from, step * 1.2), width: job.info.width, height: job.info.height, fps: 10)
        while let b = try close.next() { try Task.checkCancellation(); let v = try autoreleasepool { try score(b) }; if v > top { top = v; chosen = b; best.at = near }; near += 0.1 }
        guard let b = chosen else { throw PulsoError("The cover picture could not be read from the video.") }
        let out = CGRect(x: 0, y: 0, width: s.size.width, height: s.size.height), path = try ClipRenderer.camera(job), n = Int((best.at - job.start) * Double(s.fps)), visit = path.visit(n), whole = visit == nil && path.isWide(n)
        var img = ClipRenderer.compose(CIImage(cvPixelBuffer: b), whole ? .blur : s.framing, path.at(n), ClipRenderer.visibleFraction(job.info, s.size), out, facecam: path.facecam, pieces: visit?.pieces ?? (whole && path.facecam == nil ? nil : path.pieces))
        img = s.grade.suited(job).apply(img, in: out, frame: 0); if let l = s.extras.logoImage(out) { img = l.composited(over: img).cropped(to: out) }
        let line = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if !line.isEmpty {
            var style = s.title; style.animation = .none; style.size = max(style.size, 92); if style.backing == .none, style.outline < 8 { style.outline = 10 }
            let place = try style.position ?? TitlePlacer.centre(on: img, title: TitleRenderer(line, style: style, canvas: out.size), canvas: out.size)
            let title = TitleRenderer(line, style: style, canvas: out.size, centre: place); if let o = title.overlay(at: min(1, style.duration / 2)) { img = o.composited(over: img).cropped(to: out) }
        }
        try ClipRenderer.context.writeJPEGRepresentation(of: img, to: file, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.92])
    }
}
