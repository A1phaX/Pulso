import CoreVideo
import Foundation

/// Slides, formulas and drawings. Their meaning is spread over the whole picture, so cutting to the middle loses half of it.
enum Drawn {
    /// Filmed footage has noise and shading everywhere. A slide has one tone over most of the picture, the same to the last digit,
    /// and lines or letters that stand out from it. Gives how much of the width those take up, or nil for anything filmed.
    static func width(_ b: CVPixelBuffer) -> Double? {
        CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(b, 0) else { return nil }
        let p = base.assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRowOfPlane(b, 0), w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b)
        return width(w, h) { p[$1 * stride + $0] }
    }
    static func width(_ w: Int, _ h: Int, _ at: (Int, Int) -> UInt8) -> Double? {
        guard w > 40, h > 20 else { return nil }
        var tones = [Int](repeating: 0, count: 256); for y in 0..<h { for x in 0..<w { tones[Int(at(x, y))] += 1 } }
        guard let paper = tones.indices.max(by: { tones[$0] < tones[$1] }) else { return nil }
        let even = tones[max(0, paper - 2)...min(255, paper + 2)].reduce(0, +); guard Double(even) > 0.55 * Double(w * h) else { return nil }
        var columns = [Int](repeating: 0, count: w), ink = 0
        for y in 0..<h { for x in 0..<w where abs(Int(at(x, y)) - paper) > 40 { columns[x] += 1; ink += 1 } }
        // An empty slide says nothing, and a picture on a plain background is no drawing.
        guard Double(ink) > 0.002 * Double(w * h), Double(ink) < 0.4 * Double(w * h) else { return nil }
        var sum = 0, left = 0, right = w - 1
        for x in 0..<w { sum += columns[x]; if Double(sum) >= 0.02 * Double(ink) { left = x; break } }
        sum = 0; for x in (0..<w).reversed() { sum += columns[x]; if Double(sum) >= 0.02 * Double(ink) { right = x; break } }
        return Double(max(0, right - left + 1)) / Double(w)
    }

    /// A dark curtain behind a speaker can be as even as a slide. A shot with a face in it is filmed, so it keeps its usual framing.
    static func withoutPeople(_ seen: [Double?], every step: Int, faces: [Int], cuts: [Int]) -> [Double?] {
        func shot(_ f: Int) -> Int { cuts.filter { $0 <= f }.count }
        let filmed = Dictionary(grouping: faces, by: shot).mapValues(\.count)
        return seen.enumerated().map { i, w in
            let n = shot(i * step), near = faces.contains { shot($0) == n && abs($0 - i * step) <= step * 2 }
            return near || (filmed[n] ?? 0) >= 3 ? nil : w
        }
    }

    /// The parts of a clip that show such a picture and would lose some of it. One range over everything when most of the clip does,
    /// so that the view does not jump back and forth in a lesson.
    static func shots(_ seen: [Double?], every step: Int, crop: Double, total: Int, cuts: [Int]) -> [ClosedRange<Int>] {
        guard crop < 0.8, total > 1, !seen.isEmpty else { return [] }
        let cut = seen.map { ($0 ?? 0) > crop * 0.94 }, share = Double(cut.filter { $0 }.count) / Double(seen.count)
        if share >= 0.5 { return [0...(total - 1)] }
        var out: [ClosedRange<Int>] = [], i = 0
        while i < cut.count {
            guard cut[i] else { i += 1; continue }
            var j = i; while j + 1 < cut.count, cut[j + 1] || (j + 2 < cut.count && cut[j + 2]) { j += 1 }
            if j - i >= 3 {
                var a = max(0, i * step - step / 2), b = min(total - 1, j * step + step / 2)
                if let c = cuts.last(where: { abs($0 - a) <= step }) { a = c }; if let c = cuts.first(where: { abs($0 - b) <= step }) { b = c - 1 }
                if a < b { out.append(a...b) }
            }
            i = j + 1
        }
        return out
    }
    static func shots(_ job: RenderJob, crop: Double, scene: SceneAnalysis) throws -> [ClosedRange<Int>] {
        guard crop < 0.8, !job.game else { return [] }
        let w = min(480, job.info.width), r = try FrameReader(job.source, start: job.start, duration: job.span, width: w, height: max(2, job.info.height * w / max(1, job.info.width)), fps: 2)
        var seen: [Double?] = []; while let b = try r.next() { try Task.checkCancellation(); seen.append(width(b)) }
        let step = max(1, job.settings.fps / 2)
        return shots(withoutPeople(seen, every: step, faces: scene.samples.filter { !$0.faces.isEmpty }.map(\.frame), cuts: scene.cuts), every: step, crop: crop, total: job.sourceFrames, cuts: scene.cuts)
    }
}
