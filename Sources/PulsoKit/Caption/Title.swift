import CoreGraphics
import CoreImage
import CoreText
import Foundation
import Vision

/// Draws the opening title over the moving picture. The app preview and the exporter both use this class.
public final class TitleRenderer {
    public let style: TitleStyle, canvas: CGSize, text: String
    /// The drawn title, trimmed to its own bounds.
    public let image: CGImage?
    /// Where the title rests, origin bottom left.
    public let frame: CGRect
    static let exit = 0.35

    /// `centre` is used when the style leaves the position open.
    public init(_ text: String, style: TitleStyle, canvas: CGSize, centre: Double = 0.2) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.text = text; self.style = style; self.canvas = canvas
        guard !text.isEmpty, let d = Self.draw(text, style, canvas) else { image = nil; frame = .zero; return }
        image = d
        let w = CGFloat(d.width), h = CGFloat(d.height), safe = Self.safe(canvas)
        let y = min(safe.maxY - h, max(safe.minY, canvas.height * (1 - (style.position ?? centre)) - h / 2))
        frame = CGRect(x: ((canvas.width - w) / 2).rounded(), y: y.rounded(), width: w, height: h)
    }

    /// Below the platform's top bar and above its buttons.
    static func safe(_ c: CGSize) -> CGRect {
        let tall = c.height > c.width * 1.2
        return CGRect(x: c.width * 0.06, y: c.height * (tall ? 0.19 : 0.05), width: c.width * 0.88, height: c.height * (tall ? 0.71 : 0.90))
    }

    public struct Pose: Sendable { public var alpha = 1.0, scale = 1.0, dy = 0.0, reveal = 1.0 }
    /// The title is already readable on the first frame, because that frame is often the cover. Nil once it has gone.
    public func pose(at t: Double) -> Pose? {
        guard image != nil, t >= 0, t < style.duration else { return nil }
        func ease(_ x: Double) -> Double { 1 - pow(1 - min(1, max(0, x)), 3) }
        var p = Pose(); let i = ease(t / 0.35), left = style.duration - t, o = left < Self.exit ? pow(1 - left / Self.exit, 2) : 0, u = Double(min(canvas.width, canvas.height)) / 1080
        switch style.animation {
        case .none: return p
        case .fade: p.alpha = 0.75 + 0.25 * i
        case .pop: p.scale = 1 - 0.1 * exp(-7 * t) * cos(t * 14)
        case .rise: p.dy = -36 * u * (1 - i)
        case .drop: p.dy = 36 * u * (1 - i)
        case .wipe: p.reveal = 0.35 + 0.65 * i
        }
        p.alpha *= 1 - o
        switch style.animation { case .pop: p.scale -= 0.06 * o; case .rise: p.dy += 50 * u * o; case .drop: p.dy -= 50 * u * o; case .wipe: p.reveal = min(p.reveal, 1 - o); p.alpha = 1; default: break }
        return p
    }

    /// The title at a moment, ready to lay over a frame.
    func overlay(at t: Double) -> CIImage? {
        guard let p = pose(at: t), let image else { return nil }
        var i = CIImage(cgImage: image)
        if p.reveal < 1 { i = i.cropped(to: CGRect(x: 0, y: 0, width: frame.width * p.reveal, height: frame.height)) }
        if p.alpha < 1 { i = i.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: p.alpha, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: p.alpha, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: p.alpha, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: p.alpha)]) }
        let m = CGAffineTransform(translationX: frame.midX, y: frame.midY + p.dy).scaledBy(x: p.scale, y: p.scale).translatedBy(x: -frame.width / 2, y: -frame.height / 2)
        return i.transformed(by: m)
    }

    // MARK: Layout

    /// Breaks a title into lines of similar length, with no word left alone.
    static func wrap(_ words: [String], room: CGFloat, width: (String) -> CGFloat) -> [String] {
        let whole = width(words.joined(separator: " ")), least = max(1, Int((whole / room).rounded(.up)))
        for n in least...max(least, words.count) {
            var best: (CGFloat, [String])?
            func split(_ from: Int, _ left: Int, _ got: [String], _ worst: CGFloat) {
                if let best, worst >= best.0 { return }
                if left == 1 { let l = words[from...].joined(separator: " "), w = max(worst, width(l)); if w <= room, best == nil || w < best!.0 { best = (w, got + [l]) }; return }
                guard words.count - from >= left else { return }
                for k in (from + 1)...(words.count - left + 1) { let l = words[from..<k].joined(separator: " "), w = width(l); if w > room { break }; split(k, left - 1, got + [l], max(worst, w)) }
            }
            split(0, n, [], 0)
            if let best { return best.1 }
        }
        return [words.joined(separator: " ")]
    }

    private static func draw(_ text: String, _ s: TitleStyle, _ canvas: CGSize) -> CGImage? {
        let u = min(canvas.width, canvas.height) / 1080, words = (s.uppercase ? text.uppercased() : text).split(separator: " ").map(String.init)
        var size = CGFloat(s.size) * u, lines: [String] = [], font = CTFontCreateWithName("Helvetica" as CFString, 10, nil), attr: [NSAttributedString.Key: Any] = [:]
        func line(_ t: String) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: attr)) }
        func width(_ t: String) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line(t), nil, nil, nil)) }
        let most = canvas.height > canvas.width * 1.2 ? 4 : 2
        for _ in 0..<12 { // smaller type before a fifth line
            font = Fonts.font(s.font, Double(s.weight), size)
            attr = [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorFromContextAttributeName as String): true]
            let room = safe(canvas).width - size * 0.7 - CGFloat(s.outline) * u * 2
            lines = wrap(words, room: room, width: width)
            if lines.count <= most, lines.allSatisfy({ width($0) <= room }) { break }
            size *= 0.92
        }
        let cap = CTFontGetCapHeight(font), lead = size * s.lineSpacing, padX = size * 0.34, padY = size * 0.34, edge = (CGFloat(s.outline) + CGFloat(s.shadow) * 1.5) * u + size * 0.3
        let widths = lines.map(width), W = (widths.max()! + (padX + edge) * 2).rounded(.up), H = (lead * CGFloat(lines.count - 1) + cap + (padY + edge) * 2).rounded(.up)
        guard let c = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        func color(_ x: RGBA) -> CGColor { CGColor(srgbRed: x.r, green: x.g, blue: x.b, alpha: x.a) }
        let spots = lines.indices.map { CGPoint(x: (W - widths[$0]) / 2, y: H - edge - padY - cap - lead * CGFloat($0)) }
        func box(_ r: CGRect, _ k: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil) }
        // One transparency layer, so overlapping line boxes do not darken each other when they are see-through.
        if s.backing != .none {
            c.saveGState(); c.setAlpha(s.backingColor.a); c.beginTransparencyLayer(auxiliaryInfo: nil); c.setFillColor(color(RGBA(r: s.backingColor.r, g: s.backingColor.g, b: s.backingColor.b, a: 1)))
            if s.backing == .card { c.addPath(box(CGRect(x: edge, y: edge, width: W - edge * 2, height: H - edge * 2), size * 0.3)); c.fillPath() }
            else { for i in lines.indices { c.addPath(box(CGRect(x: spots[i].x - padX, y: spots[i].y - padY, width: widths[i] + padX * 2, height: cap + padY * 2), size * 0.2)); c.fillPath() } }
            c.endTransparencyLayer(); c.restoreGState()
        }
        c.saveGState()
        if s.shadow > 0 { c.setShadow(offset: CGSize(width: 0, height: -s.shadow * 0.25 * Double(u)), blur: s.shadow * Double(u), color: color(s.shadowColor)) }
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        if s.outline > 0 { c.setTextDrawingMode(.stroke); c.setLineJoin(.round); c.setLineWidth(CGFloat(s.outline) * u); c.setStrokeColor(color(s.outlineColor)); for i in lines.indices { c.textPosition = spots[i]; CTLineDraw(line(lines[i]), c) } }
        c.setTextDrawingMode(.fill); c.setFillColor(color(s.color))
        for i in lines.indices { c.textPosition = spots[i]; CTLineDraw(line(lines[i]), c) }
        c.endTransparencyLayer(); c.restoreGState()
        return c.makeImage()
    }
}

/// Finds a place for the title that hides nothing that matters.
public enum TitlePlacer {
    /// Things to keep clear of in the finished picture, normalised, origin bottom left, with how much each one matters.
    struct Obstacle { var rect: CGRect; var weight: Double }

    static func best(_ obstacles: [Obstacle], height: Double, width: Double, safe: ClosedRange<Double>) -> Double {
        let x = (1 - width) / 2
        var pick = (cost: Double.infinity, centre: 0.2)
        for k in 0...26 {
            let c = 0.14 + Double(k) * 0.025, r = CGRect(x: x, y: 1 - c - height / 2, width: width, height: height)
            guard r.minY >= safe.lowerBound - 0.001, r.maxY <= safe.upperBound + 0.001 else { continue }
            var cost = abs(c - 0.2) * 0.25 // near the top is where people look first
            for o in obstacles { let i = o.rect.intersection(r); if !i.isNull { cost += Double(i.width * i.height / max(0.0001, o.rect.width * o.rect.height)) * o.weight; if o.weight >= 20, i.height > 0.004 { cost += 30 } } } // words over words are never worth it
            if cost < pick.cost - 1e-6 { pick = (cost, c) }
        }
        return pick.centre
    }

    /// A place on one finished picture that keeps every face in sight.
    static func centre(on img: CIImage, title: TitleRenderer, canvas: CGSize) throws -> Double {
        guard title.image != nil, let cg = ClipRenderer.context.createCGImage(img, from: CGRect(origin: .zero, size: canvas)) else { return 0.2 }
        let faces = VNDetectFaceRectanglesRequest(), text = VNRecognizeTextRequest(); text.recognitionLevel = .fast; text.minimumTextHeight = 0.02
        try VNImageRequestHandler(cgImage: cg).ask([faces, text]); var found: [Obstacle] = []
        for f in faces.results ?? [] where f.confidence > 0.4 { let b = f.boundingBox; found.append(Obstacle(rect: b.insetBy(dx: -b.width * 0.1, dy: -b.height * 0.12), weight: b.width > 0.12 ? 20 : 4)) }
        for t in text.results ?? [] where t.confidence > 0.4 { found.append(Obstacle(rect: t.boundingBox, weight: 1.5)) }
        let safe = TitleRenderer.safe(canvas)
        return best(found, height: title.frame.height / canvas.height, width: title.frame.width / canvas.width, safe: safe.minY / canvas.height...safe.maxY / canvas.height)
    }

    /// Looks at the framed picture during the opening seconds.
    public static func centre(_ job: RenderJob, path: CameraPath) throws -> Double {
        let s = job.settings, canvas = CGSize(width: s.size.width, height: s.size.height)
        let draft = TitleRenderer(job.title, style: s.title, canvas: canvas)
        guard draft.image != nil else { return 0.2 }
        let k = 540 / canvas.width, out = CGRect(x: 0, y: 0, width: 540, height: (canvas.height * k).rounded()), crop = ClipRenderer.visibleFraction(job.info, s.size)
        let w = min(960, job.info.width), span = min(s.title.duration, job.duration)
        let reader = try FrameReader(job.source, start: job.start, duration: span, width: w, height: job.info.height * w / max(1, job.info.width), fps: 2)
        var found: [Obstacle] = [], n = 0
        while let b = try reader.next(), n < 6 {
            try Task.checkCancellation()
            let img = ClipRenderer.compose(CIImage(cvPixelBuffer: b), path.isWide(n * s.fps / 2) ? .blur : s.framing, path.at(n * s.fps / 2), crop, out, facecam: path.facecam, pieces: path.pieces)
            guard let cg = ClipRenderer.context.createCGImage(img, from: out) else { continue }
            let faces = VNDetectFaceRectanglesRequest(), text = VNRecognizeTextRequest(), look = VNGenerateAttentionBasedSaliencyImageRequest()
            text.recognitionLevel = .fast; text.minimumTextHeight = 0.02
            try VNImageRequestHandler(cgImage: cg).ask([faces, text, look])
            for f in faces.results ?? [] where f.confidence > 0.4 { found.append(Obstacle(rect: f.boundingBox.insetBy(dx: -f.boundingBox.width * 0.15, dy: -f.boundingBox.height * 0.2), weight: 6)) }
            for t in text.results ?? [] where t.confidence > 0.4 { found.append(Obstacle(rect: t.boundingBox, weight: 1.5)) }
            for r in look.results?.first?.salientObjects ?? [] { found.append(Obstacle(rect: r.boundingBox, weight: 1)) }
            n += 1
        }
        // A face covered in one shot is covered, however briefly, so faces are not averaged away.
        if n > 0 { for i in found.indices where found[i].weight < 6 { found[i].weight /= Double(n) } }
        // Screen information that was kept on purpose must not end up under the title.
        for p in (path.pieces ?? []) where p.to.width * p.to.height < 0.12 { found.append(Obstacle(rect: CGRect(x: p.to.minX, y: 1 - p.to.maxY, width: p.to.width, height: p.to.height), weight: 5)) }
        if s.captions, !job.words.isEmpty {
            let c = CaptionRenderer(words: job.clipWords, style: s.style, canvas: canvas)
            for i in c.blocks.indices where c.blocks[i].start < span { let r = c.bounds(i).insetBy(dx: -20, dy: -30); found.append(Obstacle(rect: CGRect(x: r.minX / canvas.width, y: r.minY / canvas.height, width: r.width / canvas.width, height: r.height / canvas.height), weight: 20)) }
        }
        let safe = TitleRenderer.safe(canvas)
        return best(found, height: draft.frame.height / canvas.height, width: draft.frame.width / canvas.width, safe: safe.minY / canvas.height...safe.maxY / canvas.height)
    }
}
