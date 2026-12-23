import CoreGraphics
import CoreText
import Foundation

/// Draws one piece of text and its way in and out. Preview and export both use this class.
final class TextPainter {
    struct Unit { let line: CTLine; let origin: CGPoint; let width: CGFloat; let row: Int }
    let cue: TextCue, canvas: CGSize
    /// The words at rest, origin bottom left.
    private(set) var bounds = CGRect.null
    private var units: [Unit] = [], rows: [CGRect] = [], size: CGFloat = 0
    private var rested: CGImage?

    init(_ cue: TextCue, canvas: CGSize) { self.cue = cue; self.canvas = canvas; lay() }

    /// Joined scripts and right-to-left text must be shaped a line at a time.
    static func isRightToLeft(_ t: String) -> Bool { t.unicodeScalars.contains { (0x0590...0x08FF).contains($0.value) || (0xFB1D...0xFEFC).contains($0.value) } }

    private func lay() {
        let l = cue.look, u = min(canvas.width, canvas.height) / 1080, safe = TitleRenderer.safe(canvas), room = min(safe.width, canvas.width * l.measure)
        let paragraphs = (l.uppercase ? cue.text.uppercased() : cue.text).components(separatedBy: "\n").map { $0.split(separator: " ").map(String.init) }.filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else { return }
        size = CGFloat(l.size) * u
        var font = Fonts.font(l.font, l.weight, size), lines: [String] = []
        func attr(_ t: String) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTKernAttributeName as String): l.tracking * u, .init(kCTForegroundColorFromContextAttributeName as String): true])) }
        func width(_ t: String) -> CGFloat { CGFloat(CTLineGetTypographicBounds(attr(t), nil, nil, nil)) }
        for _ in 0..<24 { // smaller type before leaving the space it has
            font = Fonts.font(l.font, l.weight, size)
            if l.italic, let i = CTFontCreateCopyWithSymbolicTraits(font, size, nil, .traitItalic, .traitItalic) { font = i }
            lines = paragraphs.flatMap { TitleRenderer.wrap($0, room: room, width: width) }
            let tall = size * l.lineSpacing * CGFloat(lines.count)
            if tall <= safe.height * 0.9, lines.allSatisfy({ width($0) <= room + 0.5 }) { break }
            size *= 0.92
        }
        let cap = CTFontGetCapHeight(font), lead = size * l.lineSpacing, height = lead * CGFloat(lines.count - 1) + cap
        let top = min(safe.maxY, max(safe.minY + height, canvas.height * (1 - l.position) + height / 2)), left = (canvas.width - room) / 2
        for (i, t) in lines.enumerated() {
            let w = width(t), y = top - cap - lead * CGFloat(i)
            var x = switch l.alignment { case .left: left; case .center: (canvas.width - w) / 2; case .right: left + room - w }
            rows.append(CGRect(x: x, y: y, width: w, height: cap))
            if l.animation == .words, !Self.isRightToLeft(t) {
                let space = width("n n") - width("nn")
                for word in t.split(separator: " ") { let q = attr(String(word)), ww = CGFloat(CTLineGetTypographicBounds(q, nil, nil, nil)); units.append(Unit(line: q, origin: CGPoint(x: x, y: y), width: ww, row: i)); x += ww + space }
            } else { units.append(Unit(line: attr(t), origin: CGPoint(x: x, y: y), width: w, row: i)) }
        }
        bounds = rows.reduce(.null) { $0.union($1) }
    }

    /// Seconds until every word has arrived.
    var arrival: Double {
        let l = cue.look
        switch l.animation { case .none: return 0; case .words, .lines: return l.enter + Double(max(0, units.count - 1)) * step; case .type: return Double(cue.text.count) * 0.035; default: return l.enter }
    }
    /// Words follow one another evenly, and never so slowly that the last has no time to be read.
    private var step: Double { let l = cue.look; return min(l.animation == .words ? 0.16 : 0.45, max(0.02, (cue.end - cue.start) * 0.45 / Double(max(1, units.count)))) }

    func image(at t: Double) -> CGImage? {
        guard t >= cue.start, t < cue.end, !units.isEmpty else { return nil }
        let l = cue.look, since = t - cue.start, left = cue.end - t, out = l.leave > 0 ? min(1, left / l.leave) : 1
        let still = since >= arrival && out >= 1 && l.animation != .grow
        if still, let rested { return rested }
        func ease(_ x: Double) -> Double { let v = min(1, max(0, x)); return 1 - pow(1 - v, 3) }
        guard let c = CGContext(data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        func color(_ x: RGBA) -> CGColor { CGColor(srgbRed: x.r, green: x.g, blue: x.b, alpha: x.a) }
        let u = Double(min(canvas.width, canvas.height)) / 1080, whole = l.animation == .fade || l.animation == .rise || l.animation == .grow ? ease(since / l.enter) : 1
        c.setAlpha(whole * out); c.beginTransparencyLayer(auxiliaryInfo: nil)
        if l.animation == .grow { let k = 1 + 0.05 * since / max(0.1, cue.end - cue.start) - 0.12 * (1 - whole); c.translateBy(x: bounds.midX, y: bounds.midY); c.scaleBy(x: k, y: k); c.translateBy(x: -bounds.midX, y: -bounds.midY) }
        if l.animation == .rise { c.translateBy(x: 0, y: -46 * u * (1 - whole)) }
        if l.backing != .none {
            c.setFillColor(color(l.backingColor)); let grown = l.animation == .none ? 1 : ease(since / l.enter)
            if l.backing == .card { let r = bounds.insetBy(dx: -size * 0.6, dy: -size * 0.6); c.addPath(CGPath(roundedRect: r, cornerWidth: size * 0.12, cornerHeight: size * 0.12, transform: nil)); c.fillPath() }
            else { for r in rows { var b = r.insetBy(dx: -size * 0.24, dy: -size * 0.24); b.size.width *= grown; c.fill(b) } }
        }
        c.setLineJoin(.round)
        if l.shadow > 0 { c.setShadow(offset: CGSize(width: 0, height: -l.shadow * 0.15 * u), blur: l.shadow * u, color: color(l.shade)) }
        var typed = l.animation == .type ? Int(since / 0.035) : .max
        for (i, q) in units.enumerated() {
            let p = l.animation == .words || l.animation == .lines ? ease((since - Double(i) * step) / l.enter) : 1
            guard p > 0, typed > 0 else { continue }
            c.saveGState(); c.setAlpha(p); c.beginTransparencyLayer(auxiliaryInfo: nil)
            if l.animation == .type { // uncovers letters in reading order
                let n = CTLineGetStringRange(q.line).length
                if typed < n { let x = CTLineGetOffsetForStringIndex(q.line, typed, nil), rtl = CTLineGetGlyphRuns(q.line) as! [CTRun]; let back = rtl.first.map { CTRunGetStatus($0).contains(.rightToLeft) } ?? false
                    c.clip(to: CGRect(x: back ? q.origin.x + x : q.origin.x - size, y: q.origin.y - size, width: back ? q.width - x + size : x + size, height: size * 3)) }
                typed -= n
            }
            let dy = l.animation == .lines ? -22 * u * (1 - p) : l.animation == .words ? -10 * u * (1 - p) : 0
            c.textPosition = CGPoint(x: q.origin.x, y: q.origin.y + dy)
            if l.outline > 0 { c.setTextDrawingMode(.stroke); c.setLineWidth(l.outline * u); c.setStrokeColor(color(l.shade)); CTLineDraw(q.line, c); c.textPosition = CGPoint(x: q.origin.x, y: q.origin.y + dy) }
            c.setTextDrawingMode(.fill); c.setFillColor(color(l.color)); CTLineDraw(q.line, c)
            c.endTransparencyLayer(); c.restoreGState()
        }
        c.endTransparencyLayer()
        let img = c.makeImage(); if still { rested = img }
        return img
    }
}
