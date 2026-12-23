import Foundation

/// Crop centre for each output frame, normalised to the source.
public struct CameraPath: Codable, Sendable {
    public var x: [Double], y: [Double]
    /// Share of the clip in which a face guided the framing.
    public var tracked: Double
    /// The player's camera in the source, when it goes above the game. Origin top left.
    public var facecam: CGRect? = nil
    /// Set when a game keeps information on screen that a plain crop would cut: which part of the source goes where. It replaces
    /// the ordinary crop and the camera-over-game layout for the whole clip.
    public var pieces: [Protected.Layout.Piece]? = nil
    /// Frames that show the whole picture, because a big result such as VICTORY would lose letters in the crop.
    public var wide: [ClosedRange<Int>] = []
    /// Times when the player's camera comes up over the game, as it often does for a scare or a win, and how both are shown then.
    public struct Visit: Codable, Sendable { public var frames: ClosedRange<Int>, camera: CGRect, pieces: [Protected.Layout.Piece] }
    public var visits: [Visit] = []
    public func visit(_ frame: Int) -> Visit? { visits.first { $0.frames.contains(frame) } }
    public func isWide(_ frame: Int) -> Bool { wide.contains { $0.contains(frame) } }
    public init(x: [Double], y: [Double], tracked: Double) { self.x = x; self.y = y; self.tracked = tracked }
    public func at(_ i: Int) -> (Double, Double) { x.isEmpty ? (0.5, 0.5) : (x[min(i, x.count - 1)], y[min(i, y.count - 1)]) }
}

public enum CameraPlanner {
    struct Track { var id: Int; var last: Face; var lastFrame: Int; var seen: [Int: Face] = [:] }

    /// `crop` is the visible fraction of the source, for example 0.316 wide for 9:16 out of 16:9.
    public static func plan(_ a: SceneAnalysis, crop: (width: Double, height: Double), followSpeaker: Bool) -> CameraPath {
        var xs = [Double](repeating: 0.5, count: a.frames), ys = xs, guided = 0
        let edges = [0] + a.cuts.filter { $0 > 0 && $0 < a.frames } + [a.frames]
        for (s, e) in zip(edges, edges.dropFirst()) where e > s {
            let samples = a.samples.filter { $0.frame >= s && $0.frame < e }
            let targets = subjects(samples, fps: a.fps, crop: crop.width, followSpeaker: followSpeaker)
            guard !targets.isEmpty else { continue } // nothing to follow: stay centred
            guided += e - s
            move(targets, s..<e, fps: a.fps, crop: crop, &xs, &ys)
        }
        return CameraPath(x: xs, y: ys, tracked: a.frames > 0 ? Double(guided) / Double(a.frames) : 0)
    }

    static func tracks(_ samples: [FaceSample], fps: Double) -> [Track] {
        var out: [Track] = []
        for s in samples {
            var used = Set<Int>()
            for f in s.faces.sorted(by: { $0.width > $1.width }) {
                let near = out.indices.filter { !used.contains($0) && Double(s.frame - out[$0].lastFrame) < fps * 2 }
                    .map { ($0, hypot(out[$0].last.midX - f.midX, out[$0].last.midY - f.midY)) }.min { $0.1 < $1.1 }
                if let (i, d) = near, d < max(f.width, out[i].last.width) * 0.9 {
                    out[i].last = f; out[i].lastFrame = s.frame; out[i].seen[s.frame] = f; used.insert(i)
                } else {
                    used.insert(out.count); out.append(Track(id: out.count, last: f, lastFrame: s.frame, seen: [s.frame: f]))
                }
            }
        }
        // A face seen only once or twice in a long shot is usually a false detection.
        let need = samples.count >= 8 ? 3 : 1
        return out.filter { $0.seen.count >= need }
    }

    /// Where the camera should look at each sampled frame.
    static func subjects(_ samples: [FaceSample], fps: Double, crop: Double, followSpeaker: Bool) -> [(frame: Int, x: Double, y: Double, subject: Int)] {
        let all = tracks(samples, fps: fps)
        guard !all.isEmpty else { return [] }
        /// Mouth movement around a moment. A talking mouth keeps changing; a smile stays put.
        func talking(_ t: Track, _ frame: Int) -> Double {
            let near = t.seen.filter { abs(Double($0.key - frame)) <= fps * 0.8 }.sorted { $0.key < $1.key }.map(\.value.mouth)
            return near.count < 2 ? 0 : zip(near, near.dropFirst()).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(near.count - 1)
        }
        var current: Int?, challenger: (Int, Int)?, out: [(frame: Int, x: Double, y: Double, subject: Int)] = []
        for s in samples {
            let visible = all.filter { t in t.seen.keys.contains { abs(Double($0 - s.frame)) <= fps } }
            guard !visible.isEmpty else { current = nil; continue }
            func face(_ t: Track) -> Face { t.seen.min { abs($0.key - s.frame) < abs($1.key - s.frame) }!.value }
            // Everyone fits: show everyone and keep the camera still.
            let lo = visible.map { face($0).x }.min()!, hi = visible.map { face($0).x + face($0).width }.max()!
            if visible.count > 1, hi - lo < crop * 0.85 {
                current = -1; out.append((s.frame, (lo + hi) / 2, visible.map { face($0).midY }.reduce(0, +) / Double(visible.count), -1)); continue
            }
            func rank(_ t: Track) -> Double { let f = face(t); return followSpeaker ? talking(t, s.frame) * 10 + f.width * 0.05 : f.width * f.height }
            let best = visible.max { rank($0) < rank($1) }!
            if current == nil || !visible.contains(where: { $0.id == current }) { current = best.id; challenger = nil }
            else if best.id != current, rank(best) > rank(visible.first { $0.id == current }!) * 1.4 {
                // Someone else must hold the floor before the camera moves to them.
                if challenger?.0 != best.id { challenger = (best.id, s.frame) }
                if Double(s.frame - challenger!.1) >= fps * 0.6 {
                    // Decision lags the change of speaker, so apply it from when the challenge began.
                    let since = challenger!.1
                    for i in out.indices where out[i].frame >= since {
                        if let f = best.seen.min(by: { abs($0.key - out[i].frame) < abs($1.key - out[i].frame) })?.value { out[i] = (out[i].frame, f.midX, f.midY, best.id) }
                    }
                    current = best.id; challenger = nil
                }
            } else { challenger = nil }
            let f = face(visible.first { $0.id == current }!)
            out.append((s.frame, f.midX, f.midY, current!))
        }
        return out
    }

    /// Holds still inside a dead zone, eases outside it, and jumps between people like an edit.
    static func move(_ t: [(frame: Int, x: Double, y: Double, subject: Int)], _ frames: Range<Int>, fps: Double, crop: (width: Double, height: Double), _ xs: inout [Double], _ ys: inout [Double]) {
        func clampX(_ v: Double) -> Double { crop.width >= 1 ? 0.5 : min(1 - crop.width / 2, max(crop.width / 2, v)) }
        func clampY(_ v: Double) -> Double { crop.height >= 1 ? 0.5 : min(1 - crop.height / 2, max(crop.height / 2, v)) }
        func eye(_ y: Double) -> Double { y + crop.height * 0.08 } // faces sit slightly above centre
        var x = clampX(t[0].x), y = clampY(eye(t[0].y)), goalX = x, goalY = y, subject = t[0].subject, k = 0
        let ease = 1 - exp(-1 / (fps * 0.35))
        for f in frames {
            while k + 1 < t.count, t[k + 1].frame <= f { k += 1 }
            let tx = clampX(t[k].x), ty = clampY(eye(t[k].y))
            if t[k].subject != subject {
                subject = t[k].subject; goalX = tx; goalY = ty
                if abs(tx - x) > crop.width * 0.4 { x = tx; y = ty }
            }
            if abs(tx - goalX) > crop.width * 0.10 { goalX = tx }
            if abs(ty - goalY) > crop.height * 0.10 { goalY = ty }
            x += (goalX - x) * ease; y += (goalY - y) * ease
            xs[f] = x; ys[f] = y
        }
    }
}
