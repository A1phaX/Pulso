import CoreGraphics
import Foundation

/// The usual look of a gaming short: the player's camera on top, the game below.
public enum Facecam {
    /// Share of the output height given to the player's camera.
    public static let share = 0.36

    /// Faces grouped by place alone, because the game behind the camera may cut as often as it likes.
    static func spots(_ a: SceneAnalysis) -> [[Face]] {
        var spots: [[Face]] = []
        for s in a.samples { for f in s.faces where f.width < 0.17 && f.width > 0.02 {
            if let i = spots.firstIndex(where: { abs($0[0].midX - f.midX) < 0.05 && abs($0[0].midY - f.midY) < 0.08 && $0[0].width / f.width < 1.7 && f.width / $0[0].width < 1.7 }) { spots[i].append(f) } else { spots.append([f]) }
        } }
        return spots
    }
    /// Leaves out pictures of faces, such as a portrait in a health bar. They sit in one exact spot from shot to shot, which no filmed person does.
    static func withoutPortraits(_ a: SceneAnalysis) -> SceneAnalysis {
        func shot(_ f: Int) -> Int { a.cuts.filter { $0 <= f }.count }
        var at: [[(frame: Int, face: Face)]] = []
        for s in a.samples { for f in s.faces where f.width < 0.12 {
            if let i = at.firstIndex(where: { abs($0[0].face.midX - f.midX) < 0.05 && abs($0[0].face.midY - f.midY) < 0.08 }) { at[i].append((s.frame, f)) } else { at.append([(s.frame, f)]) }
        } }
        func middle(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
        // Most sightings within a few pixels of the same point. A real person passing through the spot does not hide the picture.
        let still: [(x: Double, y: Double)] = at.compactMap { g in
            let x = middle(g.map(\.face.midX)), y = middle(g.map(\.face.midY)), exact = g.filter { abs($0.face.midX - x) < 0.005 && abs($0.face.midY - y) < 0.008 }
            return exact.count >= 12 && Double(exact.count) >= Double(g.count) * 0.75 && Set(exact.map { shot($0.frame) }).count >= 3 ? (x, y) : nil
        }
        guard !still.isEmpty else { return a }
        var out = a
        for i in out.samples.indices { out.samples[i].faces.removeAll { f in f.width < 0.12 && still.contains { abs($0.x - f.midX) < 0.015 && abs($0.y - f.midY) < 0.025 } } }
        return out
    }
    /// Typical distance from the average.
    static func spread(_ v: [Double]) -> Double { let m = v.reduce(0, +) / Double(max(1, v.count)); return (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(max(1, v.count))).squareRoot() }

    /// Finds a player's camera: one small face that stays in the same spot near an edge for most of the clip.
    /// Returns the part of the source to show, normalised, origin top left. Nil when the footage is not laid out that way.
    static func find(_ a: SceneAnalysis, source: (width: Int, height: Int), panel: Double) -> CGRect? {
        guard a.samples.count >= 6, source.width > source.height else { return nil }
        let spots = spots(a)
        func middle(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
        let steady = spots.filter { s in
            guard Double(s.count) >= Double(a.samples.count) * 0.55 else { return false }
            // A person moves a little all the time. A portrait in a health bar does not: 0.003 measured, against 0.020 to 0.027 for real cameras.
            guard spread(s.map(\.midX)) + spread(s.map(\.midY)) > 0.008 else { return false }
            let x = middle(s.map(\.midX)), y = middle(s.map(\.midY))
            return x < 0.3 || x > 0.7 || ((y < 0.25 || y > 0.75) && abs(x - 0.5) > 0.12)
        }
        guard let s = steady.max(by: { $0.count < $1.count }) else { return nil }
        // Another large face means this is a conversation or a vlog, not a camera over a game.
        let big = a.samples.filter { $0.faces.contains { $0.width >= 0.17 } }.count
        if Double(big) > Double(a.samples.count) * 0.2 { return nil }
        let fw = middle(s.map(\.width)), x = middle(s.map(\.midX)), y = middle(s.map(\.midY)), aspect = Double(source.width) / Double(source.height)
        // Wide enough for the shoulders, and never past the edge of the picture.
        var h = min(0.5, fw * aspect * 1.9), w = h * panel / aspect
        if w > 0.42 { w = 0.42; h = w * aspect / panel }
        let left = min(1 - w, max(0, x - w / 2)), top = min(1 - h, max(0, y - h * 0.45))
        return CGRect(x: left, y: top, width: w, height: h)
    }

    /// Whether the camera is missing for a good moment at the start or the end of the clip.
    static func comesOrGoes(_ a: SceneAnalysis, _ camera: CGRect, fps: Double) -> Bool {
        let seen = a.samples.filter { $0.faces.contains { camera.contains(CGPoint(x: $0.midX, y: $0.midY)) } }.map(\.frame)
        guard let f = seen.first, let l = seen.last else { return false }; return Double(f) > fps * 1.5 || Double(a.frames - l) > fps * 1.5
    }
    /// A camera that comes and goes: a small face in one place near an edge for a while. Returns the frames it was seen in, and what to show.
    static func passing(_ a: SceneAnalysis, source: (width: Int, height: Int), panel: Double) -> [(seen: ClosedRange<Int>, before: Int, after: Int, camera: CGRect)] {
        guard source.width > source.height, a.samples.count >= 6 else { return [] }
        func middle(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
        var spots: [[(Int, Face)]] = []
        for s in a.samples { for f in s.faces where f.width < 0.17 && f.width > 0.02 {
            if let i = spots.firstIndex(where: { abs($0[0].1.midX - f.midX) < 0.05 && abs($0[0].1.midY - f.midY) < 0.09 && $0[0].1.width / f.width < 1.7 && f.width / $0[0].1.width < 1.7 }) { spots[i].append((s.frame, f)) } else { spots.append([(s.frame, f)]) }
        } }
        let all = a.samples.map(\.frame), aspect = Double(source.width) / Double(source.height); var out: [(seen: ClosedRange<Int>, before: Int, after: Int, camera: CGRect)] = []
        for g in spots {
            let x = middle(g.map(\.1.midX)), y = middle(g.map(\.1.midY)), fw = middle(g.map(\.1.width))
            guard (x < 0.25 || x > 0.75) && (y < 0.35 || y > 0.6), spread(g.map(\.1.midX)) + spread(g.map(\.1.midY)) > 0.004 else { continue }
            var h = min(0.5, fw * aspect * 1.9), w = h * panel / aspect; if w > 0.42 { w = 0.42; h = w * aspect / panel }
            let box = CGRect(x: min(1 - w, max(0, x - w / 2)), y: min(1 - h, max(0, y - h * 0.45)), width: w, height: h)
            var runs: [[Int]] = []
            for f in g.map(\.0) { if let l = runs.last?.last, Double(f - l) < a.fps * 1.2 { runs[runs.count - 1].append(f) } else { runs.append([f]) } }
            for r in runs where Double(r.last! - r[0]) > a.fps * 1.2 {
                guard Double(r.count) >= Double(all.filter { $0 >= r[0] && $0 <= r.last! }.count) * 0.5 else { continue }
                out.append((r[0]...r.last!, all.last { $0 < r[0] } ?? 0, all.first { $0 > r.last! } ?? a.frames, box))
            }
        }
        return out.sorted { $0.seen.lowerBound < $1.seen.lowerBound }
    }
    /// Whether a straight upright line stands beside the face the whole time while the rest of the picture moves: the side of a camera window.
    static func framed(_ box: CGRect, _ seen: ClosedRange<Int>, _ job: RenderJob) throws -> Bool {
        let fps = Double(job.settings.fps), long = Double(seen.count) / fps, w = min(960, job.info.width), h = job.info.height * w / max(1, job.info.width), n = 10
        let r = try FrameReader(job.source, start: job.start + Double(seen.lowerBound) / fps, duration: long, width: w, height: h, fps: Double(n) / long)
        var looks: [[SIMD2<Float>]] = []; while looks.count < n, let b = try r.next() { try Task.checkCancellation(); looks.append(autoreleasepool { Protected.edges(b) }) }
        return framed(box, looks)
    }
    static func framed(_ box: CGRect, _ looks: [[SIMD2<Float>]]) -> Bool {
        guard looks.count >= 5 else { return false }
        let W = Protected.wide, H = Protected.high, need = Float(looks.count) * 0.7
        func lasting(_ x: Int, _ y: Int) -> Bool { var s = Float(0); for l in looks { s += l[y * W + x].x }; return s >= need }
        // In a room filmed from one place everything has lasting edges.
        var still = 0, any = 0; for y in stride(from: 2, to: H - 2, by: 3) { for x in stride(from: 2, to: W - 2, by: 3) { var s = SIMD2<Float>.zero, c = 0; for l in looks { let e = l[y * W + x]; if e != .zero { c += 1; s += e } }; if c * 2 >= looks.count { any += 1; if (s * s).sum().squareRoot() >= need { still += 1 } } } }
        guard any < 40 || Double(still) < Double(any) * 0.75 else { return false }
        let top = max(1, Int((box.minY + box.height * 0.1) * Double(H))), bottom = min(H - 2, Int((box.maxY - box.height * 0.1) * Double(H))); guard bottom - top > 8 else { return false }
        for x in max(2, Int((box.minX - box.width * 0.8) * Double(W)))...min(W - 3, Int((box.maxX + box.width * 0.8) * Double(W))) where abs(Double(x) / Double(W) - box.midX) > box.width * 0.18 {
            if Double((top...bottom).filter { y in lasting(x - 1, y) || lasting(x, y) || lasting(x + 1, y) }.count) >= Double(bottom - top + 1) * 0.75 { return true }
        }
        return false
    }
    /// Finds the exact frame the camera appears and leaves. A game character who stands there for a while never pops in like that, and is left out.
    static func visits(_ a: SceneAnalysis, _ job: RenderJob, panel: Double) throws -> [CameraPath.Visit] {
        let s = job.settings, fps = Double(s.fps), w = min(640, job.info.width), h = max(2, job.info.height * w / max(1, job.info.width)), slack = Int(fps * 6), last = a.frames - 1
        /// The frame at which this corner changes at once, and how sharply against its usual movement.
        func jump(_ box: CGRect, _ from: Int, _ to: Int, leaving: Bool) throws -> (frame: Int, sharp: Bool, alone: Bool) {
            let from = max(0, from), to = min(last, to); guard to > from + 1 else { return (from, false, false) }
            let r = try FrameReader(job.source, start: job.start + Double(from) / fps, duration: Double(to - from + 1) / fps, width: w, height: h, fps: fps)
            let cells = (0..<32 * 18).filter { box.contains(CGPoint(x: (Double($0 % 32) + 0.5) / 32, y: (Double($0 / 32) + 0.5) / 18)) }
            let rest = Set(0..<32 * 18).subtracting(cells); var old: [Double]?, d: [Double] = [], e: [Double] = []
            while let b = try r.next() { try Task.checkCancellation(); let g = autoreleasepool { lumaGrid(b, columns: 32, rows: 18) }; if let old { d.append(cells.reduce(0) { $0 + abs(g[$1] - old[$1]) } / Double(max(1, cells.count))); e.append(rest.reduce(0) { $0 + abs(g[$1] - old[$1]) } / Double(max(1, rest.count))) }; old = g }
            guard !d.isEmpty else { return (from, false, false) }
            // The face is often hidden for a moment, behind a hand or turned away, while the camera is still up. So the first change counts on the way out, and the last one on the way in.
            let usual = d.sorted()[d.count / 2], big = d.indices.filter { d[$0] > 7 && d[$0] > usual * 4 }
            guard let top = leaving ? big.first : big.last else { return (from, false, false) }
            return (from + top + 1, d[top] > 7 && d[top] > usual * 4, e[top] < d[top] * 0.4)
        }
        var out: [CameraPath.Visit] = []
        for p in passing(a, source: (job.info.width, job.info.height), panel: panel) {
            let opens = p.seen.lowerBound < Int(fps * 0.4), closes = last - p.seen.upperBound < Int(fps * 0.4)
            let i = opens ? (0, false, false) : try jump(p.camera, min(p.before, p.seen.lowerBound - slack), p.seen.lowerBound + 2, leaving: false), o = closes ? (last + 1, false, false) : try jump(p.camera, p.seen.upperBound - 2, max(p.after, p.seen.upperBound + slack), leaving: true)
            // In filmed footage people also stand at the edge between two cuts, so there the camera has to come up on its own.
            let own = i.1 && i.2 || o.1 && o.2, window = own && job.game ? true : own || i.1 || o.1 ? try framed(p.camera, p.seen, job) : false
            guard window else { continue }
            let from = opens ? 0 : i.1 ? i.0 : p.seen.lowerBound, to = closes ? last : o.1 ? o.0 - 1 : p.seen.upperBound
            guard Double(to - from) > fps else { continue }
            if let l = out.last, from <= l.frames.upperBound { continue }
            let z = CGSize(width: s.size.width, height: s.size.height)
            out.append(.init(frames: from...to, camera: p.camera, pieces: split(p.camera, source: Double(job.info.width) / Double(job.info.height), out: z, share: s.extras.share, below: s.extras.below)))
        }
        if !out.isEmpty { log("player camera comes up " + out.map { String(format: "%.1f-%.1f", job.start + Double($0.frames.lowerBound) / fps, job.start + Double($0.frames.upperBound) / fps) }.joined(separator: ", ")) }
        return out
    }

    /// Where the two pictures go in the output, origin bottom left.
    public static func panels(_ out: CGSize) -> (camera: CGRect, game: CGRect) {
        let h = (out.height * share).rounded()
        return (CGRect(x: 0, y: out.height - h, width: out.width, height: h), CGRect(x: 0, y: 0, width: out.width, height: out.height - h))
    }
    static func panelAspect(_ a: AspectRatio) -> Double { panelAspect(a.size) }
    static func panelAspect(_ s: (width: Int, height: Int), _ share: Double = share) -> Double { Double(s.width) / (Double(s.height) * share) }
    /// The place the person pointed out, grown to the shape of its panel and kept inside the recording.
    static func shaped(_ b: CGRect, source: Double, panel: Double) -> CGRect {
        var w = b.width, h = b.height; if w * source / h < panel { w = h * panel / source } else { h = w * source / panel }
        let k = min(1, 1 / w, 1 / h); w *= k; h *= k
        return CGRect(x: min(1 - w, max(0, b.midX - w / 2)), y: min(1 - h, max(0, b.midY - h / 2)), width: w, height: h)
    }
    /// Camera and middle of the game as two pieces, for a split of the person's own.
    static func split(_ cam: CGRect, source: Double, out: CGSize, share: Double, below: Bool) -> [Protected.Layout.Piece] {
        let shape = out.width / (out.height * (1 - share)), w = min(1, shape / source), h = w * source / shape
        return [.init(from: cam, to: CGRect(x: 0, y: below ? 1 - share : 0, width: 1, height: share)), .init(from: CGRect(x: 0.5 - w / 2, y: 0.5 - h / 2, width: w, height: h), to: CGRect(x: 0, y: below ? 0 : share, width: 1, height: 1 - share))]
    }
    /// A little closer to the middle of the camera's picture.
    public static func near(_ c: CGRect, _ k: Double) -> CGRect { k <= 1 ? c : c.insetBy(dx: c.width * (1 - 1 / k) / 2, dy: c.height * (1 - 1 / k) / 2) }
}

public extension ClipRenderer {
    /// What the player-camera detector sees: each steady spot, how often it is there, and how alive it is.
    static func faceReport(_ file: URL, from: Double, seconds: Double) async throws -> String {
        let info = try await probe(file), a = try analyzeScene(file, info: info, start: from, duration: seconds, fps: 30)
        var out = ["\(a.samples.count) samples, camera: \(Facecam.find(a, source: (info.width, info.height), panel: Facecam.panelAspect(.vertical)).map { "\($0)" } ?? "none")"]
        let p = CameraPlanner.plan(Facecam.withoutPortraits(a), crop: visibleFraction(info, .vertical), followSpeaker: true)
        out.append("camera x every 2 s: " + stride(from: 0, to: a.frames, by: 60).map { String(format: "%.2f", p.at($0).0) }.joined(separator: " "))
        for s in Facecam.spots(a) where Double(s.count) > Double(a.samples.count) * 0.3 { out.append(String(format: "at %.2f %.2f width %.3f, in %d samples, mouth moves %.4f, place moves %.5f", s[0].midX, s[0].midY, s[0].width, s.count, Facecam.spread(s.map(\.mouth)), Facecam.spread(s.map(\.midX)) + Facecam.spread(s.map(\.midY)))) }
        return out.joined(separator: "\n")
    }
}
