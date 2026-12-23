import AppKit
import CoreText

/// Draws a story as pictures for a photo post.
public struct StoryLook: Codable, Hashable, Sendable {
    public enum Shape: String, Codable, CaseIterable, Sendable { case card = "Only the card", tall = "Full screen 9:16", portrait = "Portrait 4:5" }
    public var shape = Shape.card, light = false, names = true, counts = true
    /// Text size against the usual, and the most lines one picture may carry.
    public var size = 1.0, lines = 16
    /// The person's own picture behind the card, for the full shapes.
    public var background: URL?
    public init() {}
}

public enum StoryCards {
    /// The most pictures TikTok takes in one post.
    public static let most = 35
    static let width = 1170.0

    static func font(_ s: Double, _ w: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: s, weight: w) }
    static func words(_ t: String, _ f: NSFont, _ c: NSColor, _ leading: Double) -> NSAttributedString {
        let p = NSMutableParagraphStyle(); p.minimumLineHeight = leading; p.maximumLineHeight = leading; p.baseWritingDirection = .natural; p.lineBreakMode = .byWordWrapping
        let a = NSMutableAttributedString(string: t.replacingOccurrences(of: #"\n[ \t]*\n+"#, with: "\n\n", options: .regularExpression), attributes: [.font: f, .foregroundColor: c, .paragraphStyle: p])
        // An empty line between paragraphs is half a line high.
        let n = a.string as NSString; var from = 0
        while from < n.length { let r = n.range(of: "\n\n", range: NSRange(location: from, length: n.length - from)); if r.location == NSNotFound { break }
            let h = p.mutableCopy() as! NSMutableParagraphStyle; h.minimumLineHeight = leading * 0.5; h.maximumLineHeight = leading * 0.5; a.addAttribute(.paragraphStyle, value: h, range: NSRange(location: r.location + 1, length: 1)); from = r.location + 2 }
        return a
    }
    /// Where each line of the text begins and how long it is.
    static func lines(_ a: NSAttributedString, _ w: Double) -> [NSRange] {
        let s = CTFramesetterCreateWithAttributedString(a), f = CTFramesetterCreateFrame(s, CFRange(), CGPath(rect: CGRect(x: 0, y: 0, width: w, height: 1_000_000), transform: nil), nil)
        return (CTFrameGetLines(f) as! [CTLine]).map { let r = CTLineGetStringRange($0); return NSRange(location: r.location, length: r.length) }
    }
    static func height(_ a: NSAttributedString, _ w: Double) -> Double { ceil(CTFramesetterSuggestFrameSizeWithConstraints(CTFramesetterCreateWithAttributedString(a), CFRange(), nil, CGSize(width: w, height: 1_000_000), nil).height) }

    /// Splits long text at the end of a sentence or paragraph, so no picture stops in the middle of a thought.
    static func split(_ t: String, _ width: Double, _ f: NSFont, _ leading: Double, most: Int) -> [String] {
        var rest = t, out: [String] = []
        while true {
            let a = words(rest, f, .white, leading), l = lines(a, width); if l.count <= most { break }
            let n = a.string as NSString, limit = l[most - 1].location + l[most - 1].length, piece = n.substring(to: limit)
            var cut = limit
            if let r = piece.range(of: "\n\n", options: .backwards), piece[..<r.lowerBound].utf16.count > limit * 6 / 10 { cut = piece[..<r.lowerBound].utf16.count }
            else { var last = 0; piece.enumerateSubstrings(in: piece.startIndex..., options: .bySentences) { _, r, _, _ in let e = piece[..<r.upperBound].utf16.count; if e < limit { last = e } }; if last > limit / 2 { cut = last } }
            let head = PostStory.tidy(n.substring(to: cut)); if !head.isEmpty { out.append(head) }
            rest = PostStory.tidy(n.substring(from: cut))
        }
        // One lonely line on the last picture reads better joined to the one before.
        if !rest.isEmpty { if let p = out.last, lines(words(rest, f, .white, leading), width).count <= 2, lines(words(p + " " + rest, f, .white, leading), width).count <= most + 2 { out[out.count - 1] = p + (p.hasSuffix("\n") ? "" : " ") + rest } else { out.append(rest) } }
        return out
    }

    /// Every picture in order.
    public static func images(_ s: PostStory, _ look: StoryLook = StoryLook()) -> [CGImage] {
        let behind = look.shape == .card ? nil : look.background.flatMap { NSImage(contentsOf: $0)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
        var out: [CGImage] = []
        if !s.title.isEmpty, let i = post(s, look) { out.append(place(i, look, behind)) }
        let f = font(43 * look.size), lead = 54 * look.size
        for (k, c) in s.cards.enumerated() where !c.text.isEmpty {
            let parts = split(c.text, width - 96, f, lead, most: max(4, look.lines))
            for (n, t) in parts.enumerated() { if let i = answer(c, t, part: n, of: parts.count, look, tint: k) { out.append(place(i, look, behind)) } }
        }
        return out
    }

    private struct Ink { var ground, text, soft, link, tag: NSColor
        static func of(_ l: StoryLook) -> Ink {
            func c(_ h: Int) -> NSColor { NSColor(srgbRed: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: 1) }
            return l.light ? Ink(ground: c(0xFFFFFF), text: c(0x1C1C1C), soft: c(0x6A6D70), link: c(0x0B5FBF), tag: c(0xD6204E)) : Ink(ground: c(0x1A1A1B), text: c(0xD7DADC), soft: c(0x8E9092), link: c(0x4F9FE6), tag: c(0xFF5C82))
        }
    }
    private static func canvas(_ w: Double, _ h: Double, _ draw: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let was = NSGraphicsContext.current; NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false); draw(c); NSGraphicsContext.current = was; return c.makeImage()
    }
    /// Text with its top at `y` from the top of the picture.
    private static func put(_ a: NSAttributedString, _ x: Double, _ y: Double, _ w: Double, in c: CGContext, _ H: Double) {
        let h = height(a, w) + 4; CTFrameDraw(CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(a), CFRange(), CGPath(rect: CGRect(x: x, y: H - y - h, width: w, height: h), transform: nil), nil), c)
    }
    private static func one(_ t: String, _ f: NSFont, _ c: NSColor) -> NSAttributedString { NSAttributedString(string: t, attributes: [.font: f, .foregroundColor: c]) }
    /// A plain face in a colour that belongs to the name. Nobody's real picture is used.
    private static func face(_ name: String?, _ n: Int, _ r: CGRect, _ c: CGContext) {
        let key = name.map { $0.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF } } ?? n * 5 + 2
        let hue = Double(key % 12) / 12
        c.saveGState(); c.addEllipse(in: r); c.clip()
        c.setFillColor(NSColor(hue: hue, saturation: 0.42, brightness: 0.80, alpha: 1).cgColor); c.fill(r)
        c.setFillColor(NSColor(hue: hue, saturation: 0.62, brightness: 0.42, alpha: 1).cgColor)
        let w = r.width; c.fillEllipse(in: CGRect(x: r.midX - w * 0.19, y: r.minY + w * 0.44, width: w * 0.38, height: w * 0.38)); c.fillEllipse(in: CGRect(x: r.midX - w * 0.36, y: r.minY - w * 0.40, width: w * 0.72, height: w * 0.76))
        c.restoreGState()
    }
    private static func post(_ s: PostStory, _ look: StoryLook) -> CGImage? {
        let k = Ink.of(look), title = words(s.title, font(56 * look.size, .semibold), k.text, 68 * look.size), th = height(title, width - 96)
        let who = look.names ? s.author : nil, head = s.community != nil || who != nil || s.age != nil, foot = look.counts && (s.votes != nil || s.comments != nil)
        var y = 40.0; let top = y; if head { y += 96 + 28 }; let tag = y; if s.adult { y += 58 }; let ty = y; y += th; let fy = y + 34; if foot { y += 34 + 56 }; let H = y + 40
        return canvas(width, H) { c in
            c.setFillColor(k.ground.cgColor); c.fill(CGRect(x: 0, y: 0, width: width, height: H))
            if head {
                face(s.community ?? who, 0, CGRect(x: 48, y: H - top - 96, width: 96, height: 96), c)
                let under = NSMutableAttributedString(); if let who { under.append(one("u/" + who, font(36), k.link)) }
                if let a = s.age { under.append(one((who == nil ? "" : "  •  ") + a, font(36), k.soft)) }
                if let r = s.community { put(one(r, font(37, .medium), k.soft), 168, under.length == 0 ? top + 25 : top, width - 220, in: c, H); if under.length > 0 { put(under, 168, top + 48, width - 220, in: c, H) } }
                else { put(under, 168, top + 25, width - 220, in: c, H) }
            }
            if s.adult { put(one("NSFW", font(36, .bold), k.tag), 48, tag, 300, in: c, H) }
            put(title, 48, ty, width - 96, in: c, H)
            if foot {
                var x = 48.0
                func item(_ symbol: String, _ t: String) {
                    if let i = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 38, weight: .semibold).applying(.init(paletteColors: [k.soft]))) { i.draw(in: CGRect(x: x, y: H - fy - 50, width: i.size.width, height: i.size.height)); x += i.size.width + 16 }
                    let a = one(t, font(38, .semibold), k.soft); put(a, x, fy + 2, 400, in: c, H); x += a.size().width + 72
                }
                if let v = s.votes { item("arrow.up", v) }; if let v = s.comments { item("bubble.left", v) }
            }
        }
    }
    private static func answer(_ a: PostStory.Card, _ t: String, part: Int, of: Int, _ look: StoryLook, tint: Int) -> CGImage? {
        let k = Ink.of(look), text = words(t, font(43 * look.size), k.text, 54 * look.size), th = height(text, width - 96), name = look.names ? a.author : nil
        let head = (name != nil || a.age != nil) && part == 0, more = of > 1
        let ty = head ? 36.0 + 88 + 26 : 44, H = ty + th + (more ? 34 + 44 : 0) + 40
        return canvas(width, H) { c in
            c.setFillColor(k.ground.cgColor); c.fill(CGRect(x: 0, y: 0, width: width, height: H))
            if head {
                face(name, tint, CGRect(x: 48, y: H - 36 - 88, width: 88, height: 88), c)
                let l = NSMutableAttributedString(); if let name { l.append(one(name, font(37, .semibold), k.soft)) }; if let g = a.age { l.append(one((name == nil ? "" : "  •  ") + g, font(37), k.soft)) }
                put(l, 160, 36 + 21, width - 210, in: c, H)
            }
            put(text, 48, ty, width - 96, in: c, H)
            if more { put(one("\(part + 1) of \(of)", font(33, .medium), k.soft), 48, ty + th + 34, 400, in: c, H) }
        }
    }
    /// The card by itself, or set into a full picture.
    private static func place(_ i: CGImage, _ look: StoryLook, _ behind: CGImage?) -> CGImage {
        guard look.shape != .card else { return i }
        let W = 1080.0, H = look.shape == .tall ? 1920.0 : 1350, side = 44.0, w = W - side * 2, room = H * (look.shape == .tall ? 0.72 : 0.92)
        let k = min(w / Double(i.width), room / Double(i.height)), z = CGSize(width: Double(i.width) * k, height: Double(i.height) * k)
        return canvas(W, H) { c in
            c.setFillColor((look.light ? NSColor(white: 0.93, alpha: 1) : NSColor.black).cgColor); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
            if let b = behind { let s = max(W / Double(b.width), H / Double(b.height)); let bw = Double(b.width) * s, bh = Double(b.height) * s; c.draw(b, in: CGRect(x: (W - bw) / 2, y: (H - bh) / 2, width: bw, height: bh)); c.setFillColor(NSColor(white: 0, alpha: 0.28).cgColor); c.fill(CGRect(x: 0, y: 0, width: W, height: H)) }
            // A little above the middle, clear of the words TikTok writes along the bottom.
            let r = CGRect(x: (W - z.width) / 2, y: (H - z.height) / 2 + (look.shape == .tall ? H * 0.04 : 0), width: z.width, height: z.height)
            c.saveGState(); c.addPath(CGPath(roundedRect: r, cornerWidth: 26, cornerHeight: 26, transform: nil)); c.clip(); c.interpolationQuality = .high; c.draw(i, in: r); c.restoreGState()
        } ?? i
    }
    /// Writes numbered PNG files, and the words for the post beside them.
    @discardableResult public static func write(_ s: PostStory, _ look: StoryLook, to folder: URL) throws -> [URL] {
        let list = images(s, look); guard !list.isEmpty else { throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "There is no text to put on a picture yet."]) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A shorter story must not leave pictures of the one before it.
        for u in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where u.lastPathComponent.range(of: #"^\d\d\.png$"#, options: .regularExpression) != nil { try FileManager.default.removeItem(at: u) }
        let out = try list.enumerated().map { n, i in
            let u = folder.appending(path: String(format: "%02d.png", n + 1)); guard let d = NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try d.write(to: u, options: .atomic); return u
        }
        try s.caption.write(to: folder.appending(path: "Text for the post.txt"), atomically: true, encoding: .utf8); return out
    }
}
