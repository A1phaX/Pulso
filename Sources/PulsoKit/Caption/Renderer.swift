import CoreGraphics
import CoreText
import Foundation

/// Draws captions for one clip. The app preview and the exporter both use this class.
public final class CaptionRenderer {
    struct Glyphs { let path: CGPath; let line: CTLine; let width: CGFloat; let origin: CGPoint; let word: Word }
    struct Laid { let block: CaptionBlock; let words: [Glyphs]; let bounds: CGRect; let lineRects: [CGRect] }

    public let style: CaptionStyle
    public let canvas: CGSize
    public let blocks: [CaptionBlock]
    /// Area kept clear of platform buttons and text, in the drawing space (origin bottom left).
    public let safe: CGRect
    private let laid: [Laid]
    private let emojis: [Int: String]
    private let u: CGFloat
    private var cached: (key: [Int], image: CGImage?)?

    public init(words: [Word], style: CaptionStyle, canvas: CGSize) {
        let style = style.fitted(canvas), free = style.x != nil
        self.style = style; self.canvas = canvas
        let tall = canvas.height > canvas.width * 1.2
        safe = free ? CGRect(origin: .zero, size: canvas).insetBy(dx: canvas.width * 0.012, dy: canvas.width * 0.012) : CGRect(x: canvas.width * 0.06, y: canvas.height * (tall ? 0.19 : 0.06), width: canvas.width * 0.88, height: canvas.height * (tall ? 0.70 : 0.88))
        u = min(canvas.width, canvas.height) / 1080
        blocks = CaptionLayout.blocks(words, style: style).filter { !CaptionLayout.isGuess($0.words) }
        emojis = style.lively == true ? Extras.emojis(blocks) : [:]
        let (u, safe) = (self.u, self.safe)
        laid = blocks.map { Self.lay($0, style, u, canvas, safe) }
    }

    static func font(_ s: CaptionStyle, _ size: CGFloat) -> CTFont {
        Fonts.font(s.font, Double(s.weight), size)
    }

    private static func lay(_ b: CaptionBlock, _ s: CaptionStyle, _ u: CGFloat, _ canvas: CGSize, _ safe: CGRect) -> Laid {
        func build(_ size: CGFloat) -> ([[(Word, CTLine, CGFloat)]], CGFloat, CTFont) {
            let f = font(s, size)
            let attr: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): f, .init(kCTKernAttributeName as String): s.letterSpacing * u, .init(kCTForegroundColorFromContextAttributeName as String): true]
            func line(_ t: String) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: s.uppercase ? t.uppercased() : t, attributes: attr)) }
            let space = CTLineGetTypographicBounds(line("n n"), nil, nil, nil) - CTLineGetTypographicBounds(line("nn"), nil, nil, nil)
            return (b.lines.map { $0.map { let l = line($0.text); return ($0, l, CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil))) } }, space + CGFloat(s.outline) * u * 0.5, f)
        }
        var size = CGFloat(s.size) * u, (rows, space, f) = build(size)
        func rowWidth(_ r: [(Word, CTLine, CGFloat)]) -> CGFloat { r.reduce(0) { $0 + $1.2 } + space * CGFloat(r.count - 1) }
        let room = (s.x == nil ? safe.width : min(safe.width, canvas.width * (s.width ?? 0.88))) - CGFloat(s.outline) * u * 2 - (s.background == nil ? 0 : size * 0.7), widest = rows.map(rowWidth).max() ?? 0
        if widest > room { size *= room / widest; (rows, space, f) = build(size) } // a long word shrinks instead of leaving the screen
        let lead = size * s.lineSpacing, asc = CTFontGetCapHeight(f), height = lead * CGFloat(rows.count - 1) + asc
        var top = canvas.height * (1 - s.position) + height / 2
        let pad = s.x == nil || s.background == nil ? 0 : size * 0.34
        top = min(safe.maxY - pad, max(safe.minY + height + pad, top))
        // Placed by hand: the middle stays where it was put, and a longer line only moves over when it would leave the picture.
        let widthNow = rows.map(rowWidth).max() ?? 0, middle = s.x.map { min(safe.maxX - pad - widthNow / 2, max(safe.minX + pad + widthNow / 2, canvas.width * $0)) } ?? canvas.width / 2
        var words: [Glyphs] = [], rects: [CGRect] = []
        for (i, r) in rows.enumerated() {
            let w = rowWidth(r), y = top - asc - lead * CGFloat(i)
            var x = switch s.alignment { case .left: s.x == nil ? safe.minX + (safe.width - room) / 2 : middle - widthNow / 2; case .center: middle - w / 2; case .right: s.x == nil ? safe.maxX - (safe.width - room) / 2 - w : middle + widthNow / 2 - w }
            rects.append(CGRect(x: x, y: y, width: w, height: asc))
            // Arabic and Hebrew begin on the right. The words keep their spoken order, only their places turn round.
            let back = r.contains { TextPainter.isRightToLeft($0.0.text) }; if back { x += w }
            for (word, l, ww) in r { if back { x -= ww }; words.append(Glyphs(path: outline(l), line: l, width: ww, origin: CGPoint(x: x, y: y), word: word)); x += back ? -space : ww + space }
        }
        return Laid(block: b, words: words, bounds: rects.reduce(CGRect.null) { $0.union($1) }, lineRects: rects)
    }

    private static func outline(_ l: CTLine) -> CGPath {
        let p = CGMutablePath()
        for run in CTLineGetGlyphRuns(l) as! [CTRun] {
            let f = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont, n = CTRunGetGlyphCount(run)
            var g = [CGGlyph](repeating: 0, count: n), pos = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &g); CTRunGetPositions(run, CFRange(), &pos)
            for i in 0..<n { if let q = CTFontCreatePathForGlyph(f, g[i], nil) { p.addPath(q, transform: CGAffineTransform(translationX: pos[i].x, y: pos[i].y)) } }
        }
        return p
    }

    /// Caption bounds on the canvas, used by quality checks.
    public func bounds(_ i: Int) -> CGRect { laid[i].bounds }
    /// The words and their box at a time, or the nearest ones when nothing is said, as shares of the picture from its top left.
    public func box(at t: Double) -> CGRect? {
        guard !laid.isEmpty else { return nil }
        let i = blockIndex(at: t) ?? blocks.indices.min { abs(blocks[$0].start - t) < abs(blocks[$1].start - t) }!, size = CGFloat(style.size) * u, r = laid[i].bounds.insetBy(dx: -size * 0.35, dy: -size * 0.34)
        return CGRect(x: r.minX / canvas.width, y: 1 - r.maxY / canvas.height, width: r.width / canvas.width, height: r.height / canvas.height)
    }
    public func blockIndex(at t: Double) -> Int? { blocks.lastIndex { $0.start <= t }.flatMap { t < blocks[$0].end ? $0 : nil } }

    /// Transparent canvas-sized image, or nil when nothing is on screen. Repeated states reuse one image.
    public func image(at t: Double) -> CGImage? {
        guard let i = blockIndex(at: t) else { return nil }
        let b = laid[i], active = b.words.lastIndex { $0.word.start <= t } ?? 0
        let intro = t - b.block.start, since = t - b.words[active].word.start
        let moving = (style.animation != .none && intro < 0.4) || (style.highlight != .none && since < 0.3) || style.highlight == .karaoke
        let key = moving ? [i, active, Int(t * 1000)] : [i, active, -1]
        if let c = cached, c.key == key { return c.image }
        let img = draw(b, emojis[i], active: active, t: t, intro: moving ? intro : 9, since: moving ? since : 9)
        cached = (key, img); return img
    }

    private func draw(_ b: Laid, _ emoji: String?, active: Int, t: Double, intro: Double, since: Double) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        func color(_ x: RGBA) -> CGColor { CGColor(srgbRed: x.r, green: x.g, blue: x.b, alpha: x.a) }
        func ease(_ x: Double) -> Double { 1 - pow(1 - min(1, max(0, x)), 3) }
        func spring(_ x: Double, _ bounce: Double) -> Double { x >= 1 ? 1 : 1 - exp(-6 * x) * cos(x * bounce) }

        var alpha = 1.0, scale = 1.0, dy = 0.0
        switch style.animation {
        case .none: break
        case .fade: alpha = ease(intro / 0.15)
        case .pop: scale = 0.8 + 0.2 * spring(intro / 0.25, 5); alpha = ease(intro / 0.07)
        case .bounce: scale = 0.6 + 0.4 * spring(intro / 0.4, 11); alpha = ease(intro / 0.07)
        case .slide: dy = -40 * Double(u) * (1 - ease(intro / 0.2)); alpha = ease(intro / 0.15)
        }
        let mid = CGPoint(x: b.bounds.midX, y: b.bounds.midY)
        c.setAlpha(alpha); c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.translateBy(x: mid.x, y: mid.y + dy); c.scaleBy(x: scale, y: scale); c.translateBy(x: -mid.x, y: -mid.y)

        let size = CGFloat(style.size) * u
        if let bg = style.background {
            c.setFillColor(color(bg))
            for r in [b.bounds] { let q = r.insetBy(dx: -size * 0.35, dy: -size * 0.34); c.addPath(CGPath(roundedRect: q, cornerWidth: size * 0.24, cornerHeight: size * 0.24, transform: nil)); c.fillPath() }
        }
        /// Per-word placement: the active word may grow about its own centre.
        func transform(_ i: Int) -> CGAffineTransform {
            let w = b.words[i]; var k: CGFloat = 1
            if i == active { switch style.highlight { case .scale: k = 1 + 0.12 * CGFloat(ease(since / 0.12)); case .reveal: k = 0.7 + 0.3 * CGFloat(spring(since / 0.3, 8)); default: break } }
            let cx = w.width / 2, cy = b.lineRects[0].height / 2
            return CGAffineTransform(translationX: w.origin.x + cx, y: w.origin.y + cy).scaledBy(x: k, y: k).translatedBy(x: -cx, y: -cy)
        }
        let shown = b.words.indices.filter { style.highlight != .reveal || $0 <= active }
        if style.highlight == .box, let w = b.words.indices.contains(active) ? b.words[active] : nil {
            let r = CGRect(x: w.origin.x, y: w.origin.y, width: w.width, height: b.lineRects[0].height).insetBy(dx: -size * 0.14, dy: -size * 0.17)
            c.setFillColor(color(style.highlightColor)); c.addPath(CGPath(roundedRect: r, cornerWidth: size * 0.16, cornerHeight: size * 0.16, transform: nil)); c.fillPath()
        }
        // All outlines go down before any fill, so one word's outline never covers its neighbour.
        c.saveGState()
        if style.shadow > 0 { c.setShadow(offset: CGSize(width: 0, height: -style.shadow * 0.4 * Double(u)), blur: style.shadow * Double(u), color: color(style.shadowColor)) }
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.setLineJoin(.round); c.setLineWidth(CGFloat(style.outline) * u); c.setStrokeColor(color(style.outlineColor))
        for i in shown { var m = transform(i); if let p = b.words[i].path.copy(using: &m) {
            if style.outline > 0 { c.addPath(p); c.strokePath() } else if style.shadow > 0 { c.setFillColor(color(style.color)); c.addPath(p); c.fillPath() }
        } }
        c.endTransparencyLayer(); c.restoreGState()

        for i in shown {
            let w = b.words[i]; var m = transform(i)
            guard let p = w.path.copy(using: &m) else { continue }
            if w.path.isEmpty { c.saveGState(); c.concatenate(m); c.textPosition = .zero; CTLineDraw(w.line, c); c.restoreGState(); continue } // emoji
            let own = Voices.tint(w.word.voice); var fill = own ?? style.color
            if style.lively == true, style.highlight != .none, i < active, Extras.isKey(w.word) { fill = style.highlightColor }
            if i == active, style.highlight == .color { fill = own.map { $0.mixed(RGBA(0xFFFFFF), 0.45 * ease(since / 0.08)) } ?? style.color.mixed(style.highlightColor, ease(since / 0.08)) }
            c.setFillColor(color(fill)); c.addPath(p); c.fillPath()
            if own == nil, let g = style.gradient, !(i == active && style.highlight == .color) {
                c.saveGState(); c.addPath(p); c.clip()
                let r = p.boundingBox, grad = CGGradient(colorsSpace: nil, colors: [color(style.color), color(g)] as CFArray, locations: [0, 1])!
                c.drawLinearGradient(grad, start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.minY), options: []); c.restoreGState()
            }
            if style.highlight == .karaoke { // fills left to right as the word is spoken
                let done = min(1, max(0, (t - w.word.start) / max(0.05, w.word.end - w.word.start)))
                if done > 0 { c.saveGState(); c.addPath(p); c.clip(); c.setFillColor(color(style.highlightColor)); let r = p.boundingBox; c.fill(CGRect(x: r.minX, y: r.minY, width: r.width * done, height: r.height)); c.restoreGState() }
            }
        }
        if let emoji {
            let l = CTLineCreateWithAttributedString(NSAttributedString(string: emoji, attributes: [.init(kCTFontAttributeName as String): CTFontCreateWithName("AppleColorEmoji" as CFString, size * 1.25, nil)]))
            c.textPosition = CGPoint(x: b.bounds.midX - CGFloat(CTLineGetTypographicBounds(l, nil, nil, nil)) / 2, y: b.bounds.maxY + size * 0.5); CTLineDraw(l, c)
        }
        c.endTransparencyLayer()
        return c.makeImage()
    }
}
