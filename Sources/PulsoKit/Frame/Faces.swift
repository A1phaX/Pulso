import CoreVideo
import Foundation
import Vision

public struct Face: Codable, Hashable, Sendable {
    /// Normalised to the frame, origin at top left.
    public var x, y, width, height: Double
    /// Inner-lip height relative to the face.
    public var mouth: Double
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public init(x: Double, y: Double, width: Double, height: Double, mouth: Double = 0) { self.x = x; self.y = y; self.width = width; self.height = height; self.mouth = mouth }
}

public struct FaceSample: Codable, Sendable {
    public var frame: Int
    public var faces: [Face]
    public init(frame: Int, faces: [Face]) { self.frame = frame; self.faces = faces }
}

/// What the camera planner needs to know about a clip.
public struct SceneAnalysis: Codable, Sendable {
    public var fps: Double
    public var frames: Int
    /// First frame of every shot after the first.
    public var cuts: [Int]
    public var samples: [FaceSample]
    public init(fps: Double, frames: Int, cuts: [Int], samples: [FaceSample]) { self.fps = fps; self.frames = frames; self.cuts = cuts; self.samples = samples }
}

func detectFaces(_ b: CVPixelBuffer) throws -> [Face] {
    let r = VNDetectFaceLandmarksRequest()
    try VNImageRequestHandler(cvPixelBuffer: b, options: [:]).ask([r])
    return (r.results ?? []).filter { $0.confidence > 0.4 }.map { o in
        let q = o.boundingBox, ys = o.landmarks?.innerLips?.normalizedPoints.map { Double($0.y) } ?? []
        return Face(x: q.minX, y: 1 - q.maxY, width: q.width, height: q.height, mouth: ys.isEmpty ? 0 : ys.max()! - ys.min()!)
    }
}

/// Average brightness on a coarse grid: cheap, and stable under movement inside a shot.
func lumaGrid(_ b: CVPixelBuffer, columns: Int = 16, rows: Int = 9) -> [Double] {
    CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
    let p = CVPixelBufferGetBaseAddressOfPlane(b, 0)!.assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRowOfPlane(b, 0)
    let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b)
    var sum = [Double](repeating: 0, count: columns * rows), n = sum
    for y in Swift.stride(from: 2, to: h, by: 4) { for x in Swift.stride(from: 2, to: w, by: 4) {
        let i = (y * rows / h) * columns + x * columns / w; sum[i] += Double(p[y * stride + x]); n[i] += 1
    } }
    return zip(sum, n).map { $1 > 0 ? $0 / $1 : 0 }
}

/// A cut is a jump that stands out from the motion around it, not just a large change.
struct CutDetector {
    private var last: [Double]?, recent: [Double] = []
    mutating func isCut(_ g: [Double]) -> Bool {
        defer { last = g }
        guard let last else { return false }
        let d = zip(g, last).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(g.count)
        let usual = recent.isEmpty ? 0 : recent.reduce(0, +) / Double(recent.count)
        recent.append(d); if recent.count > 12 { recent.removeFirst() }
        if d > 9, d > usual * 4 + 3 { recent = []; return true }
        return false
    }
}

public func analyzeScene(_ url: URL, info: MediaInfo, start: Double, duration: Double, fps: Double, progress: (@Sendable (Double) -> Void)? = nil) throws -> SceneAnalysis {
    let w = min(640, info.width), h = max(2, info.height * w / max(1, info.width))
    let reader = try FrameReader(url, start: start, duration: duration, width: w, height: h, fps: fps)
    let every = max(1, Int(fps / 6)), total = max(1, Int(duration * fps))
    var out = SceneAnalysis(fps: fps, frames: 0, cuts: [], samples: []), cut = CutDetector(), sinceSample = every
    while let b = try reader.next() {
        try Task.checkCancellation()
        let isCut = cut.isCut(lumaGrid(b)); if isCut { out.cuts.append(out.frames) }
        if isCut || sinceSample >= every { try autoreleasepool { out.samples.append(FaceSample(frame: out.frames, faces: try detectFaces(b))) }; sinceSample = 0 }
        sinceSample += 1; out.frames += 1
        if out.frames % 30 == 0 { progress?(min(1, Double(out.frames) / Double(total))) }
    }
    return out
}
