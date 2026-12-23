import CoreImage
import CoreText
import Foundation
import Vision

/// Measures the picture of a reference.
enum Look {
    static let fps = 10.0
    struct Shotlist { var cuts: [Double], fades: [Double], dips: [Double] }

    // MARK: Changes

    /// Finds hard cuts, soft fades and fades through black from small brightness grids taken `fps` times a second.
    /// `words` marks the parts of the grid under text, because words appearing are not a change of picture.
    static func changes(_ g: [[Double]], fps: Double, words: [Set<Int>] = []) -> Shotlist {
        var out = Shotlist(cuts: [], fades: [], dips: []); guard g.count > 2 else { return out }
        func hidden(_ i: Int, _ j: Int) -> Set<Int> { words.isEmpty ? [] : (max(0, min(i, j))...min(words.count - 1, max(i, j))).reduce(into: Set<Int>()) { $0.formUnion(words[$1]) } }
        func far(_ a: [Double], _ b: [Double], _ skip: Set<Int>) -> Double { var d = 0.0, n = 0.0; for k in a.indices where !skip.contains(k) { d += abs(a[k] - b[k]); n += 1 }; return n < Double(a.count) * 0.25 ? 0 : d / n }
        func light(_ i: Int) -> Double { let skip = hidden(i, i); var d = 0.0, n = 0.0; for k in g[i].indices where !skip.contains(k) { d += g[i][k]; n += 1 }; return max(0, d / max(1, n) - 16) } // 16 is black in video
        let lights = g.indices.map(light), steps = (1..<g.count).map { far(g[$0], g[$0 - 1], hidden($0 - 1, $0)) }
        // Through black: a valley with light on both sides.
        for i in g.indices where lights[i] < 4 {
            let r = Int(fps * 1.2), a = lights[max(0, i - r)..<max(1, i)].max() ?? 0, b = lights[min(g.count - 1, i + 1)...min(g.count - 1, i + r)].max() ?? 0
            if min(a, b) > max(6, lights[i] * 3), !out.dips.contains(where: { abs($0 - Double(i) / fps) < 1.2 }) { out.dips.append(Double(i) / fps) }
        }
        for (k, d) in steps.enumerated() {
            let t = Double(k + 1) / fps, around = Array(steps[max(0, k - 8)..<k] + steps[min(steps.count, k + 1)..<min(steps.count, k + 5)]).sorted(), usual = around.isEmpty ? 0 : around[around.count / 2]
            if d > 8, d > usual * 4 + 3, !out.dips.contains(where: { abs($0 - t) < 1.2 }), t - (out.cuts.last ?? -9) > 0.25 { out.cuts.append(t) }
        }
        // In a fade the middle is the average of both ends. In moving footage it is not.
        var found: [(Double, Double)] = []
        for i in g.indices { for half in [3, 5, 8] where i - half >= 0 && i + half < g.count {
            let t = Double(i) / fps; if (out.cuts + out.dips).contains(where: { abs($0 - t) <= Double(half + 1) / fps }) { continue }
            let skip = hidden(i - half, i + half), a = g[i - half], b = g[i + half], d = far(a, b, skip)
            if d > 7 { let off = far(g[i], zip(a, b).map { ($0 + $1) / 2 }, skip) / d; if off < 0.2 { found.append((t, d * (1 - off))) } }
        } }
        for f in found.sorted(by: { $0.1 > $1.1 }) where !out.fades.contains(where: { abs($0 - f.0) < 1.2 }) { out.fades.append(f.0) }
        out.fades.sort(); return out
    }

    // MARK: Colour

    static func hsv(_ c: RGBA) -> (Double, Double, Double) {
        let hi = max(c.r, c.g, c.b), lo = min(c.r, c.g, c.b), d = hi - lo; guard d > 1e-6 else { return (0, 0, hi) }
        let h = hi == c.r ? (c.g - c.b) / d : hi == c.g ? 2 + (c.b - c.r) / d : 4 + (c.r - c.g) / d
        return ((h * 60 + 360).truncatingRemainder(dividingBy: 360), d / hi, hi)
    }
    struct Bitmap { var w: Int, h: Int, px: [UInt8]
        func at(_ x: Int, _ y: Int) -> RGBA { let i = (y * w + x) * 4; return RGBA(red: Double(px[i]) / 255, green: Double(px[i + 1]) / 255, blue: Double(px[i + 2]) / 255, alpha: 1) }
        func light(_ x: Int, _ y: Int) -> Double { let i = (y * w + x) * 4; return (0.2126 * Double(px[i]) + 0.7152 * Double(px[i + 1]) + 0.0722 * Double(px[i + 2])) / 255 } }
    static func bitmap(_ img: CIImage, _ r: CGRect, width: Int) -> Bitmap {
        let k = CGFloat(width) / r.width, h = max(1, Int((r.height * k).rounded())), i = img.cropped(to: r).transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY).concatenating(CGAffineTransform(scaleX: k, y: k)))
        var px = [UInt8](repeating: 0, count: width * h * 4)
        ClipRenderer.context.render(i, toBitmap: &px, rowBytes: width * 4, bounds: CGRect(x: 0, y: 0, width: width, height: h), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        return Bitmap(w: width, h: h, px: px)
    }
    static func colour(_ frames: [Bitmap], without text: [[CGRect]]) -> ReferenceDNA.Colour {
        var out = ReferenceDNA.Colour(), top: [RGBA] = [], bottom: [RGBA] = [], all: [(RGBA, Double)] = [], edge: [Double] = [], centre: [Double] = [], spreads: [Double] = []
        for (n, f) in frames.enumerated() {
            var light: [Double] = []
            for y in 0..<f.h { for x in 0..<f.w {
                let p = CGPoint(x: (Double(x) + 0.5) / Double(f.w), y: (Double(y) + 0.5) / Double(f.h)); if text[n].contains(where: { $0.insetBy(dx: -0.01, dy: -0.01).contains(p) }) { continue }
                let c = f.at(x, y), l = f.light(x, y); all.append((c, l)); light.append(l)
                if p.y < 0.35 { top.append(c) } else if p.y > 0.65 { bottom.append(c) }
                let r = hypot(p.x - 0.5, p.y - 0.5); if r > 0.56 { edge.append(l) } else if r < 0.3 { centre.append(l) }
            } }
            let m = mean(light); spreads.append((light.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(max(1, light.count))).squareRoot())
        }
        guard !all.isEmpty else { return out }
        func average(_ c: [RGBA]) -> RGBA { let n = Double(max(1, c.count)); return RGBA(red: c.reduce(0) { $0 + $1.r } / n, green: c.reduce(0) { $0 + $1.g } / n, blue: c.reduce(0) { $0 + $1.b } / n, alpha: 1) }
        let ordered = all.sorted { $0.1 < $1.1 }.map(\.0), n = ordered.count
        out.palette = Palette(top: average(top), bottom: average(bottom), glow: average(Array(ordered[(n * 94 / 100)...])), near: average(Array(ordered[..<max(1, n * 8 / 100)])))
        out.brightness = mean(all.map(\.1)); out.contrast = mean(spreads)
        out.saturation = mean(all.map { let (_, s, v) = hsv($0.0); return s * min(1, v * 2.5) })
        let a = average(all.map(\.0)); out.warmth = max(-1, min(1, (a.r - a.b) / max(0.08, (a.r + a.g + a.b) / 3) * 0.6))
        out.corners = max(0, min(1, mean(centre) - mean(edge)))
        return out
    }
    static func mean(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }
    static func middle(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.sorted()[v.count / 2] }

    // MARK: Camera

    /// Growth and travel of the view between two moments of one shot, as shares of the picture.
    static func travel(_ a: CVPixelBuffer, _ b: CVPixelBuffer) -> (zoom: Double, x: Double, y: Double)? {
        let r = VNHomographicImageRegistrationRequest(targetedCVPixelBuffer: b, options: [:])
        try? VNImageRequestHandler(cvPixelBuffer: a, options: [:]).ask([r])
        guard let m = (r.results?.first as? VNImageHomographicAlignmentObservation)?.warpTransform, abs(m.columns.2.z) > 1e-6 else { return nil }
        let w = Double(CVPixelBufferGetWidth(a)), h = Double(CVPixelBufferGetHeight(a))
        func map(_ x: Double, _ y: Double) -> (Double, Double) { let v = m * SIMD3<Float>(Float(x), Float(y), 1); return (Double(v.x / v.z), Double(v.y / v.z)) }
        // `m` brings the later picture onto the earlier one, so a view that has moved in maps to something smaller.
        let c = map(w / 2, h / 2), l = map(w * 0.25, h / 2), e = map(w * 0.75, h / 2), k = hypot(e.0 - l.0, e.1 - l.1) / (w / 2)
        guard k > 0.5, k < 2 else { return nil }
        return (1 / k - 1, (c.0 - w / 2) / w, (c.1 - h / 2) / h)
    }

    // MARK: Background

    static let scenes: [(Backdrop.Scene, Set<String>)] = [
        (.sea, ["ocean", "sea", "water", "beach", "waterways", "lake", "river", "wave", "underwater", "coast"]), (.night, ["night_sky", "moon", "star", "fireworks", "aurora", "celestial_body"]),
        (.hills, ["mountain", "hill", "land", "desert", "field", "forest", "grass", "tree", "canyon", "sunset_sunrise", "outdoor", "rocks", "snow", "road"]), (.mist, ["fog", "haze", "cloudy", "smoke", "storm", "sky", "cloud", "blue_sky"]),
        (.bokeh, ["flower", "light", "candle", "lamp", "interior_room", "plant", "people", "adult", "cityscape", "night"]), (.pattern, ["mosque", "textile", "tile", "decoration", "carpet"]), (.paper, ["document", "book", "handwriting", "newspaper", "map", "paper"]), (.shapes, ["illustrations", "chart", "diagram", "logo", "art"]),
    ]
    static let dull: Set<String> = ["structure", "material", "conveyance", "textile", "document", "printed_page", "screenshot", "text", "adult", "clothing", "machine", "portal", "container", "liquid"]
    static func subjects(_ b: CVPixelBuffer) -> [String: Double] {
        let r = VNClassifyImageRequest(); try? VNImageRequestHandler(cvPixelBuffer: b, options: [:]).ask([r])
        return Dictionary((r.results ?? []).filter { $0.confidence > 0.25 }.map { ($0.identifier, Double($0.confidence)) }, uniquingKeysWith: max)
    }
    static func background(_ seen: [[String: Double]], colour: ReferenceDNA.Colour) -> ReferenceDNA.Background {
        var sum: [String: Double] = [:]; for s in seen { for (k, v) in s { sum[k, default: 0] += v / Double(max(1, seen.count)) } }
        var out = ReferenceDNA.Background()
        out.seen = sum.filter { $0.value > 0.12 && !dull.contains($0.key) }.sorted { $0.value > $1.value }.prefix(4).map { $0.key.replacingOccurrences(of: "_", with: " ") }
        let best = scenes.map { ($0.0, $0.1.reduce(0) { $0 + (sum[$1] ?? 0) }) }.max { $0.1 < $1.1 }!
        out.scene = best.1 > 0.12 ? best.0 : colour.contrast < 0.06 ? .plain : colour.brightness < 0.3 ? .mist : .bokeh
        return out
    }
}
