import CoreGraphics
import CoreImage
import CoreText
import Foundation
import Vision

/// Measures the text of a reference: which font it resembles, its size, colour, place and timing.
enum Lettering {
    struct Line { var text: String, box: CGRect } // box in shares of the picture, origin top left
    struct Shape { var w: Int, h: Int, on: [Bool]; var ratio: Double { Double(w) / Double(max(1, h)) } }

    static func read(_ b: CVPixelBuffer) throws -> [Line] {
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = true; r.minimumTextHeight = 0.014
        try VNImageRequestHandler(cvPixelBuffer: b, options: [:]).ask([r])
        return (r.results ?? []).compactMap { o in
            guard let t = o.topCandidates(1).first, t.confidence >= 0.4, t.string.filter(\.isLetter).count >= 2 else { return nil }
            return Line(text: t.string, box: CGRect(x: o.boundingBox.minX, y: 1 - o.boundingBox.maxY, width: o.boundingBox.width, height: o.boundingBox.height))
        }
    }

    // MARK: Letters

    /// Separates letters from what is behind them. The background is whatever lies along the edges.
    static func letters(_ m: Look.Bitmap) -> (shape: Shape, color: RGBA, behind: RGBA, even: Double)? {
        var light: [Double] = []; light.reserveCapacity(m.w * m.h); for y in 0..<m.h { for x in 0..<m.w { light.append(m.light(x, y)) } }
        // The threshold that separates two groups best.
        var hist = [Double](repeating: 0, count: 64); for l in light { hist[min(63, Int(l * 64))] += 1 }
        let total = Double(light.count), sum = hist.enumerated().reduce(0) { $0 + Double($1.offset) * $1.element }; var w0 = 0.0, s0 = 0.0, best = (0.0, 32)
        for (i, h) in hist.enumerated() { w0 += h; s0 += Double(i) * h; let w1 = total - w0; if w0 < 1 || w1 < 1 { continue }; let d = s0 / w0 - (sum - s0) / w1, v = w0 * w1 * d * d; if v > best.0 { best = (v, i) } }
        let cut = (Double(best.1) + 1) / 64
        var edge: [Double] = []; for x in 0..<m.w { edge += [light[x], light[(m.h - 1) * m.w + x]] }
        let brightEdge = Double(edge.filter { $0 >= cut }.count) > Double(edge.count) / 2
        let on = light.map { brightEdge ? $0 < cut : $0 >= cut }, share = Double(on.filter { $0 }.count) / total
        guard share > 0.04, share < 0.6 else { return nil }
        // Tight around the letters. Rows with a stray point or two do not count.
        let rows = (0..<m.h).filter { y in (0..<m.w).filter { on[y * m.w + $0] }.count >= max(1, m.w / 200) }, cols = (0..<m.w).filter { x in (0..<m.h).contains { on[$0 * m.w + x] } }
        guard let t = rows.first, let b = rows.last, let l = cols.first, let r = cols.last, b - t > 6, r - l > 10 else { return nil }
        var s = Shape(w: r - l + 1, h: b - t + 1, on: []); for y in t...b { for x in l...r { s.on.append(on[y * m.w + x]) } }
        func average(_ keep: (Int) -> Bool, _ order: (Double, Double) -> Bool) -> RGBA {
            let i = light.indices.filter(keep).sorted { order(light[$0], light[$1]) }.prefix(max(1, Int(total * 0.03))), n = Double(max(1, i.count)); var c = (0.0, 0.0, 0.0)
            for k in i { let p = m.at(k % m.w, k / m.w); c.0 += p.r; c.1 += p.g; c.2 += p.b }
            return RGBA(red: c.0 / n, green: c.1 / n, blue: c.2 / n, alpha: 1)
        }
        let back = light.indices.filter { !on[$0] }.map { light[$0] }, mid = Look.mean(back)
        return (s, average({ on[$0] }, brightEdge ? (<) : (>)), average({ !on[$0] }, brightEdge ? (>) : (<)), (back.reduce(0) { $0 + ($1 - mid) * ($1 - mid) } / Double(max(1, back.count))).squareRoot())
    }

    /// A plain colour behind words is a panel only when the picture beyond the words looks different.
    static func panel(behind: RGBA, around b: CGRect, line: CGFloat, in pic: CIImage) -> Bool {
        let e = pic.extent; var apart = 0, looked = 0
        for y in [b.minY - line * 1.6, b.maxY + line * 0.9] where y >= 0 && y + line * 0.6 <= 1 {
            let r = CGRect(x: e.minX + b.minX * e.width, y: e.minY + (1 - y - line * 0.6) * e.height, width: b.width * e.width, height: line * 0.6 * e.height).intersection(e); guard r.width > 4, r.height > 2 else { continue }
            let m = Look.bitmap(pic, r, width: 24); var c = (0.0, 0.0, 0.0), n = 0.0; for v in 0..<m.h { for x in 0..<m.w { let p = m.at(x, v); c.0 += p.r; c.1 += p.g; c.2 += p.b; n += 1 } }
            looked += 1; if max(abs(c.0 / n - behind.r), abs(c.1 / n - behind.g), abs(c.2 / n - behind.b)) > 0.14 { apart += 1 }
        }
        return looked > 0 && apart == looked
    }

    static let fonts: [(String, Double)] = [
        ("Helvetica Neue", 0), ("Helvetica Neue", 0.4), ("Helvetica Neue", -0.4), ("Avenir Next", 0), ("Avenir Next", 0.4), ("Avenir Next", 0.62), ("Avenir Next Condensed", 0.4), ("Avenir Next Condensed", 0.62), ("Impact", 0), ("Futura", 0), ("Futura", 0.4),
        ("Gill Sans", 0), ("Gill Sans", 0.4), ("Arial Rounded MT Bold", 0), ("Georgia", 0), ("Georgia", 0.4), ("Times New Roman", 0), ("Times New Roman", 0.4), ("Baskerville", 0), ("Didot", 0), ("Bodoni 72", 0), ("American Typewriter", 0), ("Courier New", 0), ("Menlo", 0), ("Snell Roundhand", 0), ("Marker Felt", 0),
    ]
    /// The same words in a font on this Mac, tight around the letters. `size` is the point size that was used.
    static func drawn(_ t: String, _ f: (String, Double), size: CGFloat = 60) -> Shape? {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [.init(kCTFontAttributeName as String): Fonts.font(f.0, f.1, size), .init(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1)]))
        let b = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds); guard b.width > 4, b.height > 4, b.width < 6000 else { return nil }
        let w = Int(b.width.rounded(.up)) + 2, h = Int(b.height.rounded(.up)) + 2; var px = [UInt8](repeating: 0, count: w * h)
        let done = px.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.textPosition = CGPoint(x: 1 - b.minX, y: 1 - b.minY); CTLineDraw(line, c); return true
        }
        guard done else { return nil }
        let on = px.map { $0 > 110 }, rows = (0..<h).filter { y in (0..<w).contains { on[y * w + $0] } }, cols = (0..<w).filter { x in (0..<h).contains { on[$0 * w + x] } }
        guard let t = rows.first, let e = rows.last, let l = cols.first, let r = cols.last else { return nil }
        var s = Shape(w: r - l + 1, h: e - t + 1, on: []); for y in t...e { for x in l...r { s.on.append(on[y * w + x]) } }; return s
    }
    /// How thick the strokes are for the height of the line: twice the inked area for each step of its outline.
    static func stroke(_ s: Shape) -> Double {
        var ink = 0, edge = 0
        for y in 0..<s.h { for x in 0..<s.w where s.on[y * s.w + x] {
            ink += 1
            if x == 0 || !s.on[y * s.w + x - 1] { edge += 1 }; if x == s.w - 1 || !s.on[y * s.w + x + 1] { edge += 1 }
            if y == 0 || !s.on[(y - 1) * s.w + x] { edge += 1 }; if y == s.h - 1 || !s.on[(y + 1) * s.w + x] { edge += 1 }
        } }
        return edge == 0 ? 0 : 2 * Double(ink) / Double(edge) / Double(s.h)
    }
    /// Outlines tell fonts apart but hardly their thickness, so that is settled by the strokes, against the same font at every thickness it has.
    static func weight(of family: String, for lines: [(text: String, shape: Shape)], otherwise: Double) -> Double {
        let steps = [0, -0.4, 0.23, 0.3, 0.4, 0.56]; var votes = [Double: Int]()
        for l in lines {
            let thick = stroke(l.shape); guard thick > 0 else { continue }
            // Drawn at the height it was seen, so that small letters are compared with small letters.
            let off = steps.compactMap { w -> (Double, Double)? in
                guard let first = drawn(l.text, (family, w)), let d = drawn(l.text, (family, w), size: max(8, 60 * CGFloat(l.shape.h) / CGFloat(first.h))) else { return nil }
                return (w, abs(log(stroke(d) / thick)))
            }
            if let b = off.min(by: { $0.1 < $1.1 }) { votes[b.0, default: 0] += 1 }
        }
        let all = votes.flatMap { Array(repeating: $0.key, count: $0.value) }.sorted()
        return all.count < 2 ? otherwise : all[all.count / 2]
    }
    /// Overlap of two shapes laid on each other, less when their proportions differ.
    static func likeness(_ a: Shape, _ b: Shape) -> Double {
        let H = 36, W = max(8, min(1200, Int(Double(H) * a.ratio))); var both = 0.0, any = 0.0
        for y in 0..<H { for x in 0..<W {
            let p = a.on[min(a.h - 1, (2 * y + 1) * a.h / (2 * H)) * a.w + min(a.w - 1, (2 * x + 1) * a.w / (2 * W))], q = b.on[min(b.h - 1, (2 * y + 1) * b.h / (2 * H)) * b.w + min(b.w - 1, (2 * x + 1) * b.w / (2 * W))]
            if p && q { both += 1 }; if p || q { any += 1 }
        } }
        return both / max(1, any) * exp(-abs(log(a.ratio / b.ratio)) * 3)
    }

    // MARK: All together

    struct Seen { var time: Double, lines: [Line], picture: CIImage? }

    static func measure(_ seen: [Seen], width: Int, height: Int, step: Double) -> ReferenceDNA.Typography? {
        func key(_ t: String) -> String { t.lowercased().filter { $0.isLetter || $0.isNumber } }
        // A handle or logo is there from start to end. It is not the way the video uses words.
        var count: [String: Int] = [:]; for s in seen { for k in Set(s.lines.map { key($0.text) }) { count[k, default: 0] += 1 } }
        let fixed = seen.count >= 6 ? Set(count.filter { Double($0.value) > Double(seen.count) * 0.7 }.map(\.key)) : []
        var useful = seen.map { s in Seen(time: s.time, lines: s.lines.filter { !fixed.contains(key($0.text)) }, picture: s.picture) }
        if useful.allSatisfy({ $0.lines.isEmpty }) { useful = seen } // one text for the whole video is its message
        // Small print is not the main text.
        let tall = useful.flatMap { $0.lines.map { Double($0.box.height) } }.sorted(); guard !tall.isEmpty else { return nil }
        let big = tall[tall.count * 8 / 10]; for i in useful.indices { useful[i].lines.removeAll { Double($0.box.height) < big * 0.45 }; useful[i].lines.sort { $0.box.minY < $1.box.minY } }
        let shown = useful.filter { !$0.lines.isEmpty }; guard !shown.isEmpty else { return nil }
        var out = ReferenceDNA.Typography(); out.share = Double(shown.count) / Double(max(1, seen.count))

        // Where and how it is set
        let blocks = shown.map { s in s.lines.dropFirst().reduce(s.lines[0].box) { $0.union($1.box) } }
        out.x = Look.middle(blocks.map { Double($0.midX) }); out.y = Look.middle(blocks.map { Double($0.midY) }); out.measure = min(0.95, blocks.map { Double($0.width) }.sorted()[blocks.count * 9 / 10] + 0.02)
        let many = shown.filter { $0.lines.count > 1 }
        if many.count >= 2 {
            func wobble(_ f: (CGRect) -> CGFloat) -> Double { Look.mean(many.map { s in Look.spread(s.lines.map { Double(f($0.box)) }) }) }
            let l = wobble(\.minX), m = wobble(\.midX), r = wobble(\.maxX); out.alignment = m <= min(l, r) * 1.15 ? .center : l < r ? .left : .right
        } else { out.alignment = abs(out.x - 0.5) < 0.06 ? .center : out.x < 0.5 ? .left : .right }
        let letters = shown.flatMap { $0.lines.flatMap(\.text) }.filter(\.isLetter); out.uppercase = Double(letters.filter(\.isUppercase).count) > Double(letters.count) * 0.85

        // How long each text stays, and whether it grows
        // Text often arrives line by line and leaves the same way. All of that is one text.
        var spans: [(text: String, start: Double, end: Double, grown: Double)] = []
        for s in useful {
            let t = s.lines.map(\.text).joined(separator: " "); if t.isEmpty { continue }
            if let q = spans.last, s.time - q.end <= step * 1.6 {
                let a = key(q.text), b = key(t), k = spans.count - 1
                if same(a, b) || within(a, b) || within(b, a) {
                    spans[k].end = s.time; if b.count > a.count { if Double(b.count) > Double(a.count) * 1.1 { spans[k].grown = s.time }; spans[k].text = t }; continue
                }
            }
            spans.append((t, s.time, s.time, s.time))
        }
        // Building up means the words keep coming while the text is shown, not that it takes a moment to appear.
        let slow = spans.filter { $0.end - $0.start >= step }
        out.builds = slow.count >= 2 && slow.filter { $0.grown - $0.start > ($0.end - $0.start) * 0.5 }.count * 2 >= slow.count
        out.words = max(1, Int(Look.middle(spans.map { Double($0.text.split(separator: " ").count) }).rounded())); out.seconds = max(0.3, Look.middle(spans.map { $0.end - $0.start + step }))

        // The letters themselves, from the clearest lines
        var votes = [Double](repeating: 0, count: fonts.count), sizes: [[Double]] = fonts.map { _ in [] }, colors: [RGBA] = [], read: [(text: String, shape: Shape)] = [], flat = 0, tried = 0, gaps: [Double] = []
        let clear = shown.flatMap { s in s.lines.map { (s, $0) } }.filter { $0.1.text.count >= 4 && $0.1.text.count <= 40 }.sorted { $0.1.box.height > $1.1.box.height }
        var used = Set<String>()
        for (s, l) in clear where used.insert(key(l.text)).inserted {
            guard tried < 14, let pic = s.picture else { continue }
            let e = pic.extent, pad = l.box.height * 0.06, r = CGRect(x: e.minX + (l.box.minX - pad * 0.5) * e.width, y: e.minY + (1 - l.box.maxY - pad) * e.height, width: (l.box.width + pad) * e.width, height: (l.box.height + pad * 2) * e.height).intersection(e)
            guard r.width > 20, r.height > 8, let m = Self.letters(Look.bitmap(pic, r, width: min(1400, Int(r.width * max(1, 48 / r.height))))) else { continue }
            // Leaves or a building behind the words can end up in the shape. Then no font fits it and it says nothing about the letters.
            let like = fonts.map { f in drawn(l.text, f).map { (likeness(m.shape, $0), $0) } }
            guard (like.compactMap { $0?.0 }.max() ?? 0) > 0.34 else { continue }
            tried += 1; colors.append(m.color); read.append((l.text, m.shape)); if m.even < 0.045, panel(behind: m.behind, around: s.lines.dropFirst().reduce(s.lines[0].box) { $0.union($1.box) }, line: l.box.height, in: pic) { flat += 1 }
            let k = Double(r.width) / Double(e.width) * 1080 / Double(min(1400, Int(r.width * max(1, 48 / r.height)))) // canvas pixels for each bitmap pixel
            for i in fonts.indices { if let (v, d) = like[i] { votes[i] += v; sizes[i].append(Double(m.shape.h) * k / Double(d.h) * 60) } }
        }
        if tried > 0, let b = votes.indices.max(by: { votes[$0] < votes[$1] }) {
            out.font = fonts[b].0; out.weight = weight(of: fonts[b].0, for: read, otherwise: fonts[b].1); log("lettering: \(fonts[b].0) \(fonts[b].1), strokes say \(out.weight), over \(read.count) lines"); out.match = votes[b] / Double(tried); out.size = Look.middle(sizes[b])
            out.color = colors.sorted { Director.light($0) < Director.light($1) }[colors.count / 2]; out.backing = Double(flat) > Double(tried) * 0.7
        } else { out.size = Look.middle(shown.flatMap { $0.lines.map { Double($0.box.height) } }) * Double(height) / Double(width) * 1080 * 0.8 }
        for s in many { for (a, b) in zip(s.lines, s.lines.dropFirst()) where b.box.minY > a.box.midY { gaps.append(Double(b.box.midY - a.box.midY) * Double(height) / Double(width) * 1080) } }
        if !gaps.isEmpty, out.size > 0 { out.lineSpacing = max(0.9, min(2, Look.middle(gaps) / (out.size * 1.05))) }
        return out
    }
    /// Whether nearly all of a shorter text is found again in a longer one.
    static func within(_ a: String, _ b: String) -> Bool {
        guard a.count >= 4, a.count < b.count else { return false }
        func pairs(_ s: String) -> [String: Int] { zip(s, s.dropFirst()).reduce(into: [:]) { $0["\($1.0)\($1.1)", default: 0] += 1 } }
        let y = pairs(b); return Double(pairs(a).reduce(0) { $0 + min($1.value, y[$1.key] ?? 0) }) >= Double(a.count - 1) * 0.75
    }
    /// Reading the same words twice rarely gives exactly the same letters.
    static func same(_ a: String, _ b: String) -> Bool {
        if min(a.count, b.count) >= 14 { // several lines: one misread line or a missing one does not make it another text
            func pairs(_ s: String) -> [String: Int] { zip(s, s.dropFirst()).reduce(into: [:]) { $0["\($1.0)\($1.1)", default: 0] += 1 } }
            let x = pairs(a), y = pairs(b), both = x.reduce(0) { $0 + min($1.value, y[$1.key] ?? 0) }; if Double(2 * both) / Double(a.count + b.count - 2) > 0.72 { return true }
        }
        guard abs(a.count - b.count) <= max(1, a.count / 10), a.count > 3 else { return false }
        let x = Array(a), y = Array(b), n = min(x.count, y.count); let head = zip(x, y).prefix { $0 == $1 }.count, tail = zip(x.reversed(), y.reversed()).prefix { $0 == $1 }.count
        return head + tail >= n - max(1, n / 8)
    }
}
extension Look { static func spread(_ v: [Double]) -> Double { let m = mean(v); return v.isEmpty ? 0 : (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count)).squareRoot() } }
