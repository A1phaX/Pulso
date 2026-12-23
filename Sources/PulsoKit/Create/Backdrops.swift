import CoreGraphics
import CoreImage
import Foundation

/// The same numbers for the same seed, on every run and every Mac.
struct Dice: RandomNumberGenerator {
    private var s: UInt64
    init(_ seed: Int) { s = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ 0xD1B54A32D192ED03 }
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    mutating func unit() -> Double { Double.random(in: 0..<1, using: &self) }
    mutating func between(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
}

/// Draws a scene once as a few layers, then only moves them. Near layers move more than far ones, which gives depth.
final class BackdropPainter {
    struct Layer { var image: CIImage; var depth: Double; var driftX = 0.0, driftY = 0.0, sway = 0.0, pulse = 0.0 }
    private(set) var layers: [Layer] = []
    let size: CGSize
    /// Extra picture around the canvas for movement.
    static let margin = 0.16
    private let W: Double, H: Double

    init(_ b: Backdrop, size: CGSize) {
        self.size = size
        W = (Double(size.width) * (1 + Self.margin * 2)).rounded(); H = (Double(size.height) * (1 + Self.margin * 2)).rounded()
        var d = Dice(b.seed); let p = b.palette
        switch b.scene {
        case .plain: layers = [sky(p)]
        case .hills:
            layers = [sky(p), glow(p, d.between(0.25, 0.75), d.between(0.52, 0.62), 0.55)]
            for i in 0..<5 { let f = Double(i) / 4
                layers.append(ridge(&d, base: 0.47 - f * 0.33, rough: 0.05 + f * 0.05, color: p.bottom.mixed(p.near, 0.18 + f * 0.82), haze: p.glow, hazeAmount: 0.30 * (1 - f), depth: 0.25 + f * 0.9))
                if i < 3 { layers.append(fog(&d, p, y: 0.42 - f * 0.28, alpha: 0.20 * (1 - f * 0.5), depth: 0.3 + f * 0.8)) }
            }
        case .night:
            layers = [sky(p), stars(&d, 520, 0.9, depth: 0.05), stars(&d, 90, 2.0, depth: 0.12), glow(p, d.between(0.3, 0.7), 0.30, 0.6), moon(&d, p)]
            for i in 0..<3 { let f = Double(i) / 2; layers.append(ridge(&d, base: 0.30 - f * 0.14, rough: 0.06 + f * 0.03, color: p.bottom.mixed(p.near, 0.45 + f * 0.55), haze: p.glow, hazeAmount: 0.12 * (1 - f), depth: 0.35 + f * 0.8)) }
        case .sea: layers = sea(&d, p)
        case .mist:
            layers = [sky(p)]
            for i in 0..<4 { var l = clouds(&d, p, alpha: 0.42 - Double(i) * 0.06); l.driftX = (i % 2 == 0 ? 1 : -1) * d.between(0.006, 0.014); l.driftY = d.between(-0.004, 0.004); l.depth = 0.2 + Double(i) * 0.25; layers.append(l) }
        case .bokeh:
            layers = [sky(p)]
            for i in 0..<3 { var l = discs(&d, p, count: 12 + i * 7, radius: 0.15 - Double(i) * 0.045, alpha: 0.13 + Double(i) * 0.07); l.depth = 0.3 + Double(i) * 0.4; l.driftY = 0.004 + Double(i) * 0.004; l.sway = 0.004; layers.append(l) }
        case .paper: layers = [paper(&d, p)]
        case .pattern: layers = [sky(p), glow(p, 0.5, 0.5, 0.35), pattern(p)]
        case .shapes: layers = [sky(p)] + shapes(&d, p)
        }
    }

    /// The scene at `t` seconds. `zoom` and `shift` come from the shot's own movement.
    func image(at t: Double, zoom: Double, shift: CGPoint) -> CIImage {
        let out = CGRect(origin: .zero, size: size)
        var img = CIImage(color: .black).cropped(to: out)
        for l in layers {
            let k = 1 + (zoom - 1) * (0.35 + l.depth * 0.65), reach = Self.margin * 0.95
            func held(_ v: Double) -> Double { min(reach, max(-reach, v)) }
            let x = held(shift.x * (0.3 + l.depth * 0.7) + l.driftX * t + l.sway * sin(t * 0.5 + l.depth * 9)) * Double(size.width)
            let y = held(shift.y * (0.3 + l.depth * 0.7) + l.driftY * t) * Double(size.height)
            let m = CGAffineTransform(translationX: size.width / 2 + x, y: size.height / 2 + y).scaledBy(x: k, y: k).translatedBy(x: -W / 2, y: -H / 2)
            var i = l.image.transformed(by: m)
            if l.pulse > 0 { let a = 1 - l.pulse * (0.5 + 0.5 * sin(t * 1.3)); i = i.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: a, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: a, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: a, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: a)]) }
            img = i.composited(over: img)
        }
        return img.cropped(to: out)
    }

    // MARK: Drawing. Coordinates are shares of the layer, origin bottom left.

    private func draw(scale: Double = 1, blur: Double = 0, _ f: (CGContext) -> Void) -> CIImage {
        let w = Int(W * scale), h = Int(H * scale)
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        c.scaleBy(x: scale, y: scale); f(c)
        var i = CIImage(cgImage: c.makeImage()!)
        if blur > 0 { let r = i.extent; i = i.clampedToExtent().applyingGaussianBlur(sigma: blur * scale).cropped(to: r) }
        if scale != 1 { i = i.samplingLinear().transformed(by: CGAffineTransform(scaleX: W / Double(w), y: H / Double(h))) }
        // Kept as pixels, so blurs are not worked out again for every frame.
        if blur > 0, let g = ClipRenderer.context.createCGImage(i, from: CGRect(x: 0, y: 0, width: W, height: H)) { return CIImage(cgImage: g) }
        return i
    }
    private func cg(_ c: RGBA, _ a: Double? = nil) -> CGColor { CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: a ?? c.a) }
    private func ramp(_ c: CGContext, _ stops: [(Double, CGColor)], _ a: CGPoint, _ b: CGPoint) {
        c.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) })!, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    private func halo(_ c: CGContext, _ x: Double, _ y: Double, _ r: Double, _ col: RGBA, _ a: Double) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [cg(col, a), cg(col, a * 0.35), cg(col, 0)] as CFArray, locations: [0, 0.4, 1])!, p = CGPoint(x: x, y: y)
        c.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
    }

    /// Noise under one step of brightness keeps smooth skies from showing bands after encoding.
    private func dither(_ c: CGContext, _ amount: Double = 0.018) {
        var d = Dice(77); let n = 256
        var px = [UInt8](repeating: 0, count: n * n * 4)
        for i in 0..<(n * n) { let v = d.unit() < 0.5 ? UInt8(0) : 255, a = d.unit() * amount; px[i * 4 + 3] = UInt8(a * 255); for k in 0..<3 { px[i * 4 + k] = UInt8(Double(v) * a) } }
        let img = px.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()! }
        c.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n), byTiling: true)
    }

    private func sky(_ p: Palette) -> Layer {
        Layer(image: draw { c in ramp(c, [(0, cg(p.top)), (0.62, cg(p.top.mixed(p.bottom, 0.72))), (1, cg(p.bottom))], CGPoint(x: 0, y: H), CGPoint(x: 0, y: H * 0.18)); dither(c) }, depth: 0)
    }
    private func glow(_ p: Palette, _ x: Double, _ y: Double, _ a: Double) -> Layer {
        Layer(image: draw(scale: 0.25) { c in halo(c, x * W, y * H, W * 0.95, p.glow, a); halo(c, x * W, y * H, W * 0.28, p.glow, a * 0.8) }, depth: 0.08)
    }

    /// Rough outlines built from halving steps, like real skylines: large shapes first, detail after.
    private func outline(_ d: inout Dice, _ rough: Double) -> [Double] {
        var v = [0.0, 0.0], amp = rough
        v[0] = d.between(-rough, rough); v[1] = d.between(-rough, rough)
        for _ in 0..<9 { var n: [Double] = []; for i in 0..<(v.count - 1) { n.append(v[i]); n.append((v[i] + v[i + 1]) / 2 + d.between(-amp, amp)) }; n.append(v.last!); v = n; amp *= 0.5 }
        return v
    }
    private func ridge(_ d: inout Dice, base: Double, rough: Double, color: RGBA, haze: RGBA, hazeAmount: Double, depth: Double) -> Layer {
        let line = outline(&d, rough)
        return Layer(image: draw { c in
            let path = CGMutablePath(); path.move(to: CGPoint(x: 0, y: -10))
            for (i, v) in line.enumerated() { path.addLine(to: CGPoint(x: Double(i) / Double(line.count - 1) * W, y: (base + v) * H)) }
            path.addLine(to: CGPoint(x: W, y: -10)); path.closeSubpath()
            c.addPath(path); c.clip()
            let top = base + (line.max() ?? 0)
            ramp(c, [(0, cg(color)), (0.55, cg(color.mixed(haze, hazeAmount * 0.6))), (1, cg(color.mixed(haze, hazeAmount)))], CGPoint(x: 0, y: top * H), CGPoint(x: 0, y: (top - 0.3) * H)); dither(c)
        }, depth: depth)
    }
    private func fog(_ d: inout Dice, _ p: Palette, y: Double, alpha: Double, depth: Double) -> Layer {
        var blobs: [(Double, Double, Double)] = []; for _ in 0..<9 { blobs.append((d.unit(), y + d.between(-0.03, 0.03), d.between(0.12, 0.3))) }
        return Layer(image: draw(scale: 0.2) { c in for b in blobs { c.saveGState(); c.translateBy(x: b.0 * W, y: b.1 * H); c.scaleBy(x: 1, y: 0.24); halo(c, 0, 0, b.2 * W * 1.6, p.glow, alpha); c.restoreGState() } }, depth: depth, driftX: d.between(-0.006, 0.006))
    }
    private func stars(_ d: inout Dice, _ n: Int, _ big: Double, depth: Double) -> Layer {
        var s: [(Double, Double, Double, Double)] = []; for _ in 0..<n { let y = 1 - pow(d.unit(), 1.2) * 0.78; s.append((d.unit(), y, d.between(0.5, 1) * big * W / 1400, d.between(0.25, 1))) }
        return Layer(image: draw { c in for q in s { let r = q.2; c.setFillColor(CGColor(srgbRed: 1, green: 0.98, blue: 0.94, alpha: q.3)); c.fillEllipse(in: CGRect(x: q.0 * W - r, y: q.1 * H - r, width: r * 2, height: r * 2)); if r > 1.6 * W / 1400 { halo(c, q.0 * W, q.1 * H, r * 6, RGBA(0xFFF6E6), q.3 * 0.35) } } }, depth: depth, driftX: 0.0012, pulse: big > 1.5 ? 0.25 : 0)
    }
    private func moon(_ d: inout Dice, _ p: Palette) -> Layer {
        let x = d.between(0.3, 0.7) * W, y = 0.79 * H, r = W * 0.045
        return Layer(image: draw { c in halo(c, x, y, r * 7, p.glow, 0.32); c.saveGState(); c.setFillColor(CGColor(srgbRed: 1, green: 0.97, blue: 0.9, alpha: 0.96))
            // A crescent: the disc with another disc taken out of it.
            c.addRect(CGRect(x: 0, y: 0, width: W, height: H)); c.addEllipse(in: CGRect(x: x - r * 0.55, y: y - r * 0.8, width: r * 2, height: r * 2)); c.clip(using: .evenOdd)
            c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)); c.restoreGState() }, depth: 0.06)
    }
    private func sea(_ d: inout Dice, _ p: Palette) -> [Layer] {
        let horizon = 0.30, sun = d.between(0.35, 0.65)
        var out = [sky(p), glow(p, sun, horizon + 0.05, 0.75), Layer(image: draw { c in let r = W * 0.055; halo(c, sun * W, (horizon + 0.05) * H, r * 4, p.glow, 0.5); c.setFillColor(self.cg(p.glow.mixed(RGBA(0xFFFFFF), 0.55))); c.fillEllipse(in: CGRect(x: sun * W - r, y: (horizon + 0.05) * H - r, width: r * 2, height: r * 2)) }, depth: 0.08)]
        out.append(Layer(image: draw { c in c.clip(to: CGRect(x: 0, y: 0, width: W, height: horizon * H)); ramp(c, [(0, self.cg(p.bottom.mixed(p.near, 0.35))), (1, self.cg(p.near))], CGPoint(x: 0, y: horizon * H), .zero); dither(c) }, depth: 0.1))
        // Glints sit under the sun and spread toward the viewer. Bands move against each other, which reads as water.
        for band in 0..<5 { let f = Double(band) / 4; var g: [(Double, Double, Double, Double)] = []
            for _ in 0..<(70 + band * 26) { let y = horizon - 0.006 - f * 0.2 - d.unit() * 0.08, near = (horizon - y) / horizon; let x = sun + (d.unit() + d.unit() - 1) * (0.05 + near * 0.55); g.append((x, y, d.between(0.012, 0.05) * (0.5 + near * 1.8), d.between(0.08, 0.5) * (1 - near * 0.55))) }
            out.append(Layer(image: draw(blur: 0.8) { c in for q in g { c.setFillColor(self.cg(p.glow, q.3)); c.fillEllipse(in: CGRect(x: (q.0 - q.2 / 2) * W, y: q.1 * H, width: q.2 * W, height: H * (0.0012 + f * 0.0022))) } }, depth: 0.15 + f * 0.6, sway: (band % 2 == 0 ? 1 : -1) * (0.006 + f * 0.012), pulse: 0.3)) }
        return out
    }
    private func clouds(_ d: inout Dice, _ p: Palette, alpha: Double) -> Layer {
        var b: [(Double, Double, Double, Bool)] = []; for i in 0..<16 { b.append((d.unit(), d.unit(), d.between(0.2, 0.55), i % 3 == 0)) }
        return Layer(image: draw(scale: 0.15, blur: W * 0.03) { c in for q in b { c.saveGState(); c.translateBy(x: q.0 * W, y: q.1 * H); c.scaleBy(x: 1, y: 0.6); halo(c, 0, 0, q.2 * W, q.3 ? p.near : p.glow, alpha * (q.3 ? 0.9 : 0.6)); c.restoreGState() } }, depth: 0.3)
    }
    private func discs(_ d: inout Dice, _ p: Palette, count: Int, radius: Double, alpha: Double) -> Layer {
        var q: [(Double, Double, Double, Double)] = []; for _ in 0..<count { q.append((d.unit(), d.unit(), radius * d.between(0.45, 1), d.between(0.4, 1))) }
        return Layer(image: draw(scale: 0.5, blur: radius * W * 0.05) { c in for o in q { let r = o.2 * W, e = CGRect(x: o.0 * W - r, y: o.1 * H - r, width: r * 2, height: r * 2), col = p.glow.mixed(p.near, 1 - o.3)
            c.setFillColor(self.cg(col, alpha * o.3)); c.fillEllipse(in: e); c.setStrokeColor(self.cg(p.glow, alpha * 0.8 * o.3)); c.setLineWidth(r * 0.05); c.strokeEllipse(in: e.insetBy(dx: r * 0.03, dy: r * 0.03)) } }, depth: 0.3)
    }
    private func paper(_ d: inout Dice, _ p: Palette) -> Layer {
        var fibres: [(Double, Double, Double, Double, Double)] = []; for _ in 0..<1500 { fibres.append((d.unit(), d.unit(), d.between(0, .pi), d.between(0.004, 0.02), d.between(0.02, 0.07))) }
        var stains: [(Double, Double, Double)] = []; for _ in 0..<7 { stains.append((d.unit(), d.unit(), d.between(0.3, 0.8))) }
        return Layer(image: draw { c in
            ramp(c, [(0, self.cg(p.top)), (1, self.cg(p.bottom))], CGPoint(x: 0, y: H), CGPoint(x: W, y: 0))
            for s in stains { halo(c, s.0 * W, s.1 * H, s.2 * W, p.glow, 0.16) }
            c.setLineWidth(W / 1400)
            for f in fibres { c.setStrokeColor(self.cg(p.near, f.4)); c.move(to: CGPoint(x: f.0 * W, y: f.1 * H)); c.addLine(to: CGPoint(x: f.0 * W + cos(f.2) * f.3 * W, y: f.1 * H + sin(f.2) * f.3 * W)); c.strokePath() }
            dither(c, 0.09)
        }, depth: 0.4)
    }
    /// Interlaced eight-pointed stars, a ground used across geometric art.
    private func pattern(_ p: Palette) -> Layer {
        let cell = W / 5
        return Layer(image: draw { c in
            func star(_ x: Double, _ y: Double, _ r: Double) { for turn in [0.0, Double.pi / 4] { c.saveGState(); c.translateBy(x: x, y: y); c.rotate(by: turn); c.addRect(CGRect(x: -r * 0.707, y: -r * 0.707, width: r * 1.414, height: r * 1.414)); c.restoreGState() } }
            for (width, a) in [(W / 180, 0.10), (W / 620, 0.42)] {
                c.setStrokeColor(self.cg(p.glow, a)); c.setLineWidth(width); c.setLineJoin(.miter)
                var y = 0.0; while y < H + cell { var x = 0.0; while x < W + cell { star(x, y, cell * 0.5); star(x, y, cell * 0.27); star(x + cell / 2, y + cell / 2, cell * 0.21); x += cell }; y += cell }
                c.strokePath()
            }
        }, depth: 0.45, driftX: 0.004, driftY: 0.003)
    }
    private func shapes(_ d: inout Dice, _ p: Palette) -> [Layer] {
        let side = d.unit() < 0.5
        return [
            Layer(image: draw { c in c.setFillColor(self.cg(p.near)); c.move(to: CGPoint(x: 0, y: H * 0.30)); c.addLine(to: CGPoint(x: W, y: H * (side ? 0.46 : 0.16))); c.addLine(to: CGPoint(x: W, y: 0)); c.addLine(to: .zero); c.fillPath() }, depth: 0.5, sway: 0.006),
            Layer(image: draw { c in let r = W * 0.34, x = side ? W * 0.80 : W * 0.20; c.setFillColor(self.cg(p.glow)); c.fillEllipse(in: CGRect(x: x - r, y: H * 0.80 - r, width: r * 2, height: r * 2)) }, depth: 0.9, driftY: -0.005),
            Layer(image: draw { c in let r = W * 0.15, x = side ? W * 0.22 : W * 0.78; c.setStrokeColor(self.cg(p.glow)); c.setLineWidth(W * 0.012); c.strokeEllipse(in: CGRect(x: x - r, y: H * 0.22 - r, width: r * 2, height: r * 2)) }, depth: 1.3, driftY: 0.007),
        ]
    }
}
