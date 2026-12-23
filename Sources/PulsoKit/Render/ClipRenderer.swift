import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct RenderJob: Sendable {
    public var source: URL
    public var info: MediaInfo
    /// The same seconds in a larger picture, beginning exactly at `start`.
    public var fine: URL? = nil
    public var start: Double, end: Double
    /// Words in source time.
    public var words: [Word]
    public var settings: ExportSettings
    /// Shown over the opening seconds. Empty for none.
    public var title: String
    /// Roughly when results are shown on screen, in source time.
    public var results: [ClosedRange<Double>]
    /// Parts left out of the clip, in source time and in order.
    public var skips: [ClosedRange<Double>]
    /// Keep what a game shows on screen, such as a kill feed or scoreboard, inside the picture.
    public var protects = false
    /// The recording is a game, so faces found in it are mostly characters and do not lead the framing.
    public var game = false
    /// Roughly when the video shows sentences of its own, in source time.
    public var cards: [ClosedRange<Double>] = []
    /// Roughly when big words that are no result are up, such as "LATER".
    public var banners: [ClosedRange<Double>] = []
    /// When people react, in source time, for moving in on them.
    public var reactions: [Double] = []
    public var stickers: [Sticker] = []
    /// What is really said, when the captions show a translation.
    public var heard: [Word]?
    /// How far the view has moved in for a reaction, 1 when not at all.
    public func punch(_ t: Double) -> Double {
        reactions.reduce(1) { k, r in let x = t - clipTime(r); return max(k, x < 0 || x > 1.9 ? 1 : 1 + 0.22 * (1 - pow(1 - min(1, x / 0.16), 3)) * min(1, (1.9 - x) / 0.35)) }
    }
    /// How far captions move down while the whole wide picture is shown, so they stand under it and not on it. A share of the height.
    public func drop(whole: Bool) -> Double {
        guard whole, settings.style.x == nil, info.width > 0, info.height > 0 else { return 0 }
        let z = settings.size, h = Double(z.width) * Double(info.height) / Double(info.width) / Double(z.height), edge = 0.5 + h / 2, at = settings.style.position
        return h < 0.75 && at > 0.5 - h / 2 && at < edge + 0.055 ? max(0, min(0.75, edge + 0.055) - at) : 0
    }
    public init(source: URL, info: MediaInfo, start: Double, end: Double, words: [Word], settings: ExportSettings, title: String = "", results: [ClosedRange<Double>] = [], skips: [ClosedRange<Double>] = []) {
        self.skips = skips; self.results = results; self.source = source; self.info = info; self.start = start; self.end = end; self.words = words; self.settings = settings; self.title = settings.titles ? title : ""
    }
    public var duration: Double { frameCount / Double(settings.fps) }
    /// Whole frames, so picture and sound end together.
    var frameCount: Double { max(1, Double(sourceFrames - skipped.reduce(0) { $0 + $1.count })) }
    /// Frames from the clip's start to its end in the source, before anything is left out.
    var sourceFrames: Int { max(1, Int(((end - start) * Double(settings.fps)).rounded())) }
    public var span: Double { Double(sourceFrames) / Double(settings.fps) }
    /// The left-out frames, counted from the clip's start in the source. Picture, sound and captions all use these.
    var skipped: [Range<Int>] {
        let f = Double(settings.fps)
        return skips.compactMap { let a = max(0, Int((($0.lowerBound - start) * f).rounded())), b = min(sourceFrames, Int((($0.upperBound - start) * f).rounded())); return a < b ? a..<b : nil }
    }
    /// From source time to time in the finished clip, and back.
    public func clipTime(_ t: Double) -> Double {
        let f = Double(settings.fps), x = t - start
        return max(0, min(duration, x - skipped.reduce(0) { $0 + min(max(0, x - Double($1.lowerBound) / f), Double($1.count) / f) }))
    }
    public func sourceTime(_ t: Double) -> Double {
        let f = Double(settings.fps); var x = max(0, t)
        for s in skipped where x >= Double(s.lowerBound) / f - 1e-6 { x += Double(s.count) / f }
        return start + x
    }
    /// Where playback continues when it has run into a left-out part.
    public func resume(_ t: Double) -> Double? {
        let f = Double(settings.fps), x = t - start
        return skipped.first { x >= Double($0.lowerBound) / f && x < Double($0.upperBound) / f - 0.02 }.map { start + Double($0.upperBound) / f }
    }
    /// When the view steps closer or back: at the start of a sentence, and not more often than every three seconds unless chosen.
    public var steps: [Double] {
        guard settings.pulse > 0 else { return [] }
        let w = clipWords, gap = settings.beat ?? 3; var out: [Double] = []
        // A brisk edit may also step at a comma, and any edit may when a sentence goes on for very long.
        for (a, b) in zip(w, w.dropFirst()) where a.text.last.map({ ".?!".contains($0) || ",;:".contains($0) && (gap < 3 || b.start - (out.last ?? 0) > gap * 2) }) == true && b.start - (out.last ?? 0) >= gap && duration - b.start > 1.5 { out.append(b.start) }
        return out
    }
    public func closeness(_ t: Double, _ steps: [Double]) -> Double {
        let most = 0.12 * min(1, settings.pulse), k = steps.filter { $0 <= t }.count
        guard settings.glide == true, settings.pulse > 0 else { return max(punch(t), k % 2 == 1 ? 1 + most : 1) }
        // In over one stretch and out over the next, never standing still and never jumping.
        let a = k == 0 ? 0 : steps[k - 1], b = k < steps.count ? steps[k] : max(duration, a + 0.1), x = min(1, max(0, (t - a) / max(0.1, b - a))), y = x * x * (3 - 2 * x)
        return max(punch(t), 1 + most * (k % 2 == 0 ? y : 1 - y))
    }
    /// Few on purpose: one under the opening title, and one for each result shown, at most three.
    public var cues: [SoundCue] {
        guard settings.effects else { return [] }
        let l = settings.effectsLevel
        return (title.isEmpty ? [] : [SoundCue(.whoosh, at: 0, level: l * 0.7)]) + results.map { clipTime($0.lowerBound) }.filter { $0 > 2 && $0 < duration - 1 }.prefix(3).map { SoundCue(.impact, at: $0, level: l) }
    }
    public var clipWords: [Word] { words.compactMap { var w = $0; w.start = clipTime($0.start); w.end = clipTime($0.end); if !skips.isEmpty, w.end - w.start < min(0.03, $0.end - $0.start) { return nil }; if settings.extras.isBad(w.bare) { w.text = Extras.mask(w.text) }; return w } }
    /// Where sound is covered, in the finished clip.
    var bleeps: [ClosedRange<Double>] { settings.extras.bleep == .off ? [] : (heard ?? words).filter { settings.extras.isBad($0.bare) }.map { let a = max(0, clipTime($0.start) - 0.06), said = 0.09 * Double($0.bare.count); return a...max(a + 0.06 + said, clipTime($0.end) + 0.08) } } // short words are given too little time by the recogniser, measured on real speech
}

public struct RenderReport: Codable, Sendable { public var framing: String; public var tracked: Double; public var cuts: Int
    /// Where the title was drawn, normalised, origin top left.
    public var title: CGRect? = nil }

public enum ClipRenderer {
    /// Renders to a temporary name and moves into place, so an interrupted export never looks finished.
    public static func render(_ given: RenderJob, to out: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws -> RenderReport {
        var fitted = given; fitted.settings.grade = given.settings.grade.suited(given); let job = fitted
        let tmp = FileManager.default.temporaryDirectory.appending(path: "pulso-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let s = job.settings, video = tmp.appending(path: "v.mp4"), done = tmp.appending(path: "out.mp4")

        let crop = visibleFraction(job.info, s.size)
        var path = still(job), cuts = 0
        let tracks = s.framing.tracks
        if tracks {
            let scene = try analyzeScene(job.source, info: job.info, start: job.start, duration: job.span, fps: Double(s.fps)) { progress?($0 * 0.25) }
            path = try layout(scene, job, crop); cuts = scene.cuts.count
        }
        let base = tracks ? 0.25 : 0
        let canvas = CGSize(width: s.size.width, height: s.size.height)
        let title = job.title.isEmpty ? nil : TitleRenderer(job.title, style: s.title, canvas: canvas, centre: s.title.position == nil ? try TitlePlacer.centre(job, path: path) : 0.2)
        try await encode(job, path, crop, title, to: video) { progress?(base + $0 * (0.92 - base)) }
        try await mux(job, video: video, to: done)
        try await Sticker.sound(job.stickers.compactMap { x in x.sound.map { ($0, job.clipTime(x.at)) } }, over: done)
        progress?(1)
        try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: out.path) { _ = try FileManager.default.replaceItemAt(out, withItemAt: done) } else { try FileManager.default.moveItem(at: done, to: out) }
        return RenderReport(framing: !path.visits.isEmpty ? "game, with the player while their camera is up" : path.pieces != nil ? (path.facecam != nil ? "player camera over game, screen information kept" : "game with its screen information kept") : path.facecam != nil ? "player camera over game" : path.wide == [0...max(1, job.sourceFrames - 1)] ? "whole picture" : tracks && path.tracked == 0 ? "center (no face found)" : s.framing.rawValue, tracked: path.tracked, cuts: cuts, title: title.map { CGRect(x: $0.frame.minX / canvas.width, y: 1 - $0.frame.maxY / canvas.height, width: $0.frame.width / canvas.width, height: $0.frame.height / canvas.height) })
    }

    /// How much of the source stays visible when it fills the output shape.
    public static func visibleFraction(_ i: MediaInfo, _ a: AspectRatio) -> (width: Double, height: Double) { visibleFraction(i, a.size) }
    public static func visibleFraction(_ i: MediaInfo, _ size: (width: Int, height: Int)) -> (width: Double, height: Double) {
        let source = Double(i.width) / Double(max(1, i.height)), target = Double(size.width) / Double(size.height)
        return source > target ? (width: target / source, height: 1) : (width: 1, height: source / target)
    }

    /// A picture that does not follow anyone, in the middle or where the person put it.
    public static func still(_ job: RenderJob) -> CameraPath {
        let s = job.settings; guard s.framing == .manual else { return CameraPath(x: [0.5], y: [0.5], tracked: 0) }
        return placed(.init(x: s.manualX, y: s.manualY, zoom: s.manualZoom), job.info, s.size)
    }
    /// How far out the picture can go before all of it is shown.
    public static func farthest(_ i: MediaInfo, _ size: (width: Int, height: Int)) -> Double { let c = visibleFraction(i, size); return min(c.width, c.height) }
    public static func placed(_ p: Candidate.Placement, _ i: MediaInfo, _ size: (width: Int, height: Int)) -> CameraPath {
        let c = visibleFraction(i, size), z = min(5, max(farthest(i, size), p.zoom ?? 1)), w = min(1, c.width / z), h = min(1, c.height / z)
        let x = min(1 - w / 2, max(w / 2, p.x)), y = min(1 - h / 2, max(h / 2, p.y))
        var path = CameraPath(x: [x], y: [y], tracked: 0)
        if abs(z - 1) > 0.005 {
            let tw = w * z / c.width, th = h * z / c.height
            path.pieces = [.init(from: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), to: CGRect(x: (1 - tw) / 2, y: (1 - th) / 2, width: tw, height: th))]
        }
        return path
    }

    /// The camera movement an export would use, for the live preview.
    public static func camera(_ job: RenderJob) throws -> CameraPath {
        let s = job.settings
        guard s.framing.tracks else { return still(job) }
        let scene = try analyzeScene(job.source, info: job.info, start: job.start, duration: job.span, fps: Double(s.fps))
        return try layout(scene, job, visibleFraction(job.info, s.size))
    }

    /// Chooses between following a person and showing the player above the game.
    static func layout(_ scene: SceneAnalysis, _ job: RenderJob, _ crop: (width: Double, height: Double)) throws -> CameraPath {
        let s = job.settings, source = Double(job.info.width) / Double(max(1, job.info.height)), canvas = CGSize(width: s.size.width, height: s.size.height)
        // In a few seconds of film nearly everything stands still, so short pieces are judged by what surrounds them.
        func fixed() throws -> [CGRect] {
            let long = min(job.info.duration, max(30, job.span)), a = min(max(0, job.start - (long - job.span) / 2), max(0, job.info.duration - long))
            return Protected.regions(try Protected.looks(job.source, info: job.info, start: a, duration: long))
        }
        // A camera that only comes on during the clip is shown from then on, not as an empty corner before it.
        func shownThroughout(_ cam: CGRect) throws -> Bool {
            guard s.extras.box == nil else { return true }
            // Outside a game, a guest who sits still at the side is no camera. A real one has an edge that stays.
            if !job.game, try !Facecam.framed(cam, 0...max(1, scene.frames - 1), job) { return false }
            guard job.protects, Facecam.comesOrGoes(scene, cam, fps: Double(s.fps)) else { return true }
            return try Facecam.visits(scene, job, panel: Facecam.panelAspect(s.size, s.extras.share)).isEmpty
        }
        if s.framing == .speaker || s.framing == .gameplay, s.shape == .vertical || s.shape == .portrait,
           let cam = s.extras.box.map({ Facecam.shaped($0, source: source, panel: Facecam.panelAspect(s.size, s.extras.share)) }) ?? Facecam.find(scene, source: (job.info.width, job.info.height), panel: Facecam.panelAspect(s.size, s.extras.share)),
           try shownThroughout(cam) {
            var p = CameraPath(x: [0.5], y: [0.5], tracked: 1); p.facecam = cam
            if job.protects { p.pieces = Protected.plan(try fixed(), camera: cam, source: source, out: canvas, share: s.extras.share, below: s.extras.below).pieces }
            if p.pieces == nil, s.extras.share != Facecam.share || s.extras.below { p.pieces = Facecam.split(cam, source: source, out: canvas, share: s.extras.share, below: s.extras.below) }
            return p
        }
        let drawn = s.framing == .speaker || s.framing == .gameplay ? try Drawn.shots(job, crop: crop.width, scene: scene) : []
        if drawn.first == 0...max(1, job.sourceFrames - 1) { var p = CameraPath(x: [0.5], y: [0.5], tracked: 1); p.wide = drawn; return p }
        let visits = job.protects && (s.framing == .speaker || s.framing == .gameplay) && (s.shape == .vertical || s.shape == .portrait) ? try Facecam.visits(scene, job, panel: Facecam.panelAspect(s.size, s.extras.share)) : []
        var people = CameraPlanner.plan(Facecam.withoutPortraits(scene), crop: crop, followSpeaker: s.framing != .face)
        // In a filmed stream the person matters more than a channel logo, so this is for games and for pictures without people.
        if job.protects, s.framing == .speaker || s.framing == .gameplay, crop.width < 0.8, job.game || people.tracked < 0.25 {
            let plan = Protected.plan(try fixed(), camera: nil, source: source, out: canvas)
            if plan.whole || plan.pieces != nil {
                var p = CameraPath(x: [0.5], y: [0.5], tracked: 1); p.pieces = plan.pieces
                // "ROUND WON" is wider than the action, so the whole picture is shown while it is up.
                p.wide = plan.whole ? [0...max(1, job.sourceFrames)] : try wideShots(job, crop: crop.width, cuts: scene.cuts)
                p.visits = visits; return p
            }
        }
        people.visits = visits; people.wide = (try wideShots(job, crop: crop.width, cuts: scene.cuts) + drawn).sorted { $0.lowerBound < $1.lowerBound }; return people
    }

    /// Reads the picture closely around each known result to find exactly when it is up and whether the crop would cut it.
    static func wideShots(_ job: RenderJob, crop: Double, cuts: [Int]) throws -> [ClosedRange<Int>] {
        guard crop < 0.8 else { return [] }
        let step = 0.2, fps = Double(job.settings.fps), total = job.sourceFrames - 1
        var out: [ClosedRange<Int>] = []
        for (r, card) in job.results.map({ ($0, false) }) + job.cards.map({ ($0, true) }) {
            let a = max(job.start, r.lowerBound - (card ? 0 : 2)), b = min(job.end, r.upperBound + 0.4)
            guard b - a > 0.4 else { continue }
            let w = min(960, job.info.width), reader = try FrameReader(job.source, start: a, duration: b - a, width: w, height: job.info.height * w / max(1, job.info.width), fps: 1 / step)
            var hits: [Double] = [], t = a
            while let f = try reader.next(), t < b { try Task.checkCancellation(); if try autoreleasepool(invoking: { try card ? Eyes.cardWidth(f) : Eyes.resultWidth(f) }) > crop * 0.94 { hits.append(t) }; t += step }
            guard let first = hits.first, let last = hits.last, hits.count > 1 else { continue }
            var x = Int((first - step / 2 - job.start) * fps), y = Int((last + step - job.start) * fps)
            // Changing on a cut looks intended. Changing half a second before one looks like a mistake.
            if let c = cuts.last(where: { $0 <= x + 3 && x - $0 < Int(fps * 0.7) }) { x = c }
            if let c = cuts.first(where: { $0 > y - 3 && $0 - y < Int(fps * 0.7) }) { y = c - 1 }
            if y - x < Int(fps * 1.2) { y = x + Int(fps * 1.2) }
            x = max(0, x); y = min(total, y); if total - y < Int(fps * 0.5) { y = total }
            if x < y { out.append(x...y) }
        }
        for r in job.banners {
            let a = max(job.start, r.lowerBound - 2), b = min(job.end, r.upperBound + 0.4); guard b - a > 0.4 else { continue }
            let w = min(960, job.info.width), reader = try FrameReader(job.source, start: a, duration: b - a, width: w, height: job.info.height * w / max(1, job.info.width), fps: 1 / step)
            var hits: [(Double, CGRect)] = [], t = a
            while let f = try reader.next(), t < b { try Task.checkCancellation(); if let p = try autoreleasepool(invoking: { try Eyes.bannerPlace(f) }), p.width > crop * 0.94 { hits.append((t, p)) }; t += step }
            // Added words stand still. A sign in the scene moves with the camera.
            let m = hits.map(\.1.midX).sorted(); guard hits.count > 2, let first = hits.first?.0, let last = hits.last?.0, m[m.count * 4 / 5] - m[m.count / 5] < 0.03 else { continue }
            var x = max(0, Int((first - step / 2 - job.start) * fps)), y = min(total, Int((last + step - job.start) * fps))
            if let c = cuts.last(where: { $0 <= x + 3 && x - $0 < Int(fps * 0.7) }) { x = c }
            if let c = cuts.first(where: { $0 > y - 3 && $0 - y < Int(fps * 0.7) }) { y = c - 1 }
            if x < Int(fps * 0.5) { x = 0 }
            y = min(total, max(y, x + Int(fps))); if x < y { out.append(x...y) }
        }
        return out.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { o, r in if let l = o.last, r.lowerBound - l.upperBound < Int(fps * 0.8) { o[o.count - 1] = l.lowerBound...max(l.upperBound, r.upperBound) } else { o.append(r) } }
    }

    static let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: CGColorSpace(name: CGColorSpace.itur_709)!])

    private static func encode(_ job: RenderJob, _ path: CameraPath, _ crop: (width: Double, height: Double), _ title: TitleRenderer?, to url: URL, progress: (@Sendable (Double) -> Void)?) async throws {
        let s = job.settings, W = s.size.width, H = s.size.height, total = job.sourceFrames, skipped = job.skipped
        let writer = try FrameWriter(url, width: W, height: H, fps: s.fps, bitrate: s.bitrate)

        // Decoding larger than the crop needs wastes memory bandwidth, so 4K sources come in reduced.
        let large = job.fine == nil ? nil : try await probe(job.fine!), sw = Double(large?.width ?? job.info.width), sh = Double(large?.height ?? job.info.height)
        func enlarged(_ share: Double, _ width: Double) -> Double { width * Double(W) / (share * sw) }
        let need: Double
        if let p = path.pieces { need = p.map { enlarged($0.from.width, $0.to.width) }.max() ?? 1 }
        else if let c = path.facecam { need = enlarged(c.width, 1) }
        else { need = max(enlarged(crop.width, 1), Double(H) / (crop.height * sh)) }
        let k = min(1, max(need, path.visits.flatMap(\.pieces).map { enlarged($0.from.width, $0.to.width) }.max() ?? 0))
        let reader = try FrameReader(job.fine ?? job.source, start: job.fine == nil ? job.start : 0, duration: job.span + 0.5, width: Int(sw * k), height: Int(sh * k), fps: Double(s.fps))
        let captions = s.captions ? CaptionRenderer(words: job.clipWords, style: s.style, canvas: CGSize(width: W, height: H)) : nil
        let frame = CGRect(x: 0, y: 0, width: W, height: H), steps = job.steps, lower = (job.drop(whole: true) * Double(H)).rounded()
        let logo = s.extras.logoImage(frame), films = job.stickers.compactMap { x in x.picture.flatMap(Sticker.Film.init).map { (x, $0, job.clipTime(x.at)) } }
        var last: CVPixelBuffer?, missing = 0 // `i` counts source frames, `n` frames of the clip
        for i in 0..<total {
            try Task.checkCancellation()
            if let b = try reader.next() { last = b } else { missing += 1 }
            guard let b = last, missing <= max(2, s.fps / 2) else { writer.cancel(); throw PulsoError("The source video ends before this clip does.") }
            if skipped.contains(where: { $0.contains(i) }) { continue }
            let n = writer.frames
            try await writer.add {
                let visit = path.visit(i), whole = visit == nil && path.facecam == nil && path.isWide(i), shown = visit?.pieces ?? (whole ? nil : path.pieces), cam = visit?.camera ?? path.facecam
                let near = shown == nil && path.facecam == nil && !whole ? job.closeness(Double(n) / Double(s.fps), steps) : 1
                var img = compose(CIImage(cvPixelBuffer: b), whole ? .blur : s.framing, path.at(i), crop, frame, facecam: path.facecam.map { Facecam.near($0, job.punch(Double(n) / Double(s.fps))) }, pieces: shown.map { $0.map { p in var p = p; if p.from == cam { p.from = Facecam.near(p.from, job.punch(Double(n) / Double(s.fps))) }; return p } }, near: near)
                if near > 1, s.framing == .blur || s.framing == .original { img = img.transformed(by: CGAffineTransform(translationX: frame.midX, y: frame.height * 0.58).scaledBy(x: near, y: near).translatedBy(x: -frame.midX, y: -frame.height * 0.58)).cropped(to: frame) }
                img = s.grade.apply(img, in: frame, frame: n)
                for (x, f, at) in films { if let d = x.drawn(f, Double(n) / Double(s.fps) - at, in: frame) { img = d.composited(over: img).cropped(to: frame) } }
                if let logo { img = logo.composited(over: img).cropped(to: frame) }
                if let c = captions?.image(at: (Double(n) + 0.5) / Double(s.fps)) { let down = path.facecam == nil && (whole || shown == nil && (s.framing == .blur || s.framing == .original)) ? lower : 0; img = CIImage(cgImage: c).transformed(by: CGAffineTransform(translationX: 0, y: -down)).composited(over: img) }
                if let t = title?.overlay(at: Double(n) / Double(s.fps)) { img = t.composited(over: img).cropped(to: frame) }
                return img
            }
            if i % 15 == 0 { progress?(Double(i) / Double(total)) }
        }
        try await writer.finish()
    }

    static func compose(_ src: CIImage, _ mode: FramingMode, _ centre: (Double, Double), _ crop: (width: Double, height: Double), _ out: CGRect, facecam: CGRect? = nil, pieces: [Protected.Layout.Piece]? = nil, near: Double = 1) -> CIImage {
        let e = src.extent
        func scaled(_ i: CIImage, _ k: CGFloat) -> CIImage { let f = CIFilter.lanczosScaleTransform(); f.inputImage = i.clampedToExtent(); f.scale = Float(k); f.aspectRatio = 1
            // Enlarging softens edges. A little of that is given back, in brightness only, so no colour fringes appear.
            guard k > 1.15 else { return f.outputImage! }
            return f.outputImage!.applyingFilter("CISharpenLuminance", parameters: ["inputSharpness": min(0.55, 0.3 + (Double(k) - 1.15) * 0.3), "inputRadius": min(3, 1.2 * Double(k))]) }
        func fill(_ cx: Double, _ cy: Double) -> CIImage {
            let k = max(out.width / e.width, out.height / e.height), w = e.width * k, h = e.height * k
            let x = min(0, max(out.width - w, out.width / 2 - cx * w)), y = min(0, max(out.height - h, out.height / 2 - (1 - cy) * h))
            // Stepping closer is part of the same enlargement, because a second one would blur the picture again.
            let ax = out.midX, ay = out.height * 0.58
            return scaled(src, k * near).transformed(by: CGAffineTransform(translationX: ax + (x - ax) * near, y: ay + (y - ay) * near)).cropped(to: out)
        }
        func blurred() -> CIImage { fill(0.5, 0.5).clampedToExtent().applyingGaussianBlur(sigma: 40).cropped(to: out).applyingFilter("CIColorControls", parameters: ["inputBrightness": -0.12, "inputSaturation": 1.1]) }
        if let pieces {
            return pieces.reduce(blurred()) { under, p in
                let f = CGRect(x: e.minX + p.from.minX * e.width, y: e.minY + (1 - p.from.maxY) * e.height, width: p.from.width * e.width, height: p.from.height * e.height)
                let r = CGRect(x: p.to.minX * out.width, y: (1 - p.to.maxY) * out.height, width: p.to.width * out.width, height: p.to.height * out.height).integral
                let k = max(r.width / f.width, r.height / f.height)
                return scaled(src, k).transformed(by: CGAffineTransform(translationX: r.midX - f.midX * k, y: r.midY - f.midY * k)).cropped(to: r).composited(over: under)
            }
        }
        if let cam = facecam {
            let p = Facecam.panels(out.size)
            func place(_ part: CGRect, in r: CGRect) -> CIImage { // `part` in source pixels, origin bottom left
                let k = max(r.width / part.width, r.height / part.height)
                return scaled(src, k).transformed(by: CGAffineTransform(translationX: r.midX - part.midX * k, y: r.midY - part.midY * k)).cropped(to: r)
            }
            let c = CGRect(x: e.minX + cam.minX * e.width, y: e.minY + (1 - cam.maxY) * e.height, width: cam.width * e.width, height: cam.height * e.height)
            let gw = min(e.width, e.height * p.game.width / p.game.height), g = CGRect(x: e.midX - gw / 2, y: e.minY, width: gw, height: gw * p.game.height / p.game.width)
            return place(c, in: p.camera).composited(over: place(g, in: p.game))
        }
        guard mode == .blur || mode == .original else { return fill(centre.0, centre.1) }
        let k = min(out.width / e.width, out.height / e.height), w = e.width * k, h = e.height * k
        let r = CGRect(x: ((out.width - w) / 2).rounded(), y: ((out.height - h) / 2).rounded(), width: w.rounded(), height: h.rounded())
        let front = scaled(src, k).transformed(by: CGAffineTransform(translationX: r.minX, y: r.minY)).cropped(to: r)
        if mode == .original { return front.composited(over: CIImage(color: .black).cropped(to: out)) }
        return front.composited(over: blurred())
    }

    private static func mux(_ job: RenderJob, video: URL, to out: URL) async throws {
        let d = String(format: "%.4f", job.duration), ss = String(format: "%.4f", job.start)
        guard job.info.hasAudio else {
            guard job.settings.mixesSound else { return try await ffmpeg(["-i", video.path, "-c", "copy", "-movflags", "+faststart", out.path]) }
            return try await mixed(job, voice: nil, video: video, to: out)
        }
        let cut = ["-ss", ss, "-t", String(format: "%.4f", job.span), "-i", job.source.path], f = Double(job.settings.fps)
        // Cut in pieces of a millisecond, so the sound stays with the picture however many cuts there are.
        let select = job.skipped.isEmpty ? "" : "aresample=48000,asetnsamples=n=48:p=0,aselect='not(" + job.skipped.map { String(format: "gte(t,%.5f)*lt(t,%.5f)", Double($0.lowerBound) / f - 0.0005, Double($0.upperBound) / f - 0.0005) }.joined(separator: "+") + ")',asetpts=N/SR/TB,"
        let bad = job.bleeps, cover = bad.isEmpty ? "" : "aeval='if(" + bad.map { String(format: "between(t,%.3f,%.3f)", $0.lowerBound, $0.upperBound) }.joined(separator: "+") + (job.settings.extras.bleep == .tone ? ",0.09*sin(6283*t),val(ch))':c=same," : ",0,val(ch))':c=same,")
        let hush = job.settings.extras.clean, clean = hush > 0 ? "highpass=f=70,afftdn=nr=\(6 + hush * 18):nf=-32:tn=1," : ""
        let target = "loudnorm=I=\(job.settings.loudness):TP=-1.5:LRA=11"
        // Two passes: measuring first lets the second apply one steady gain instead of pumping.
        let r = try await run(.ffmpeg, ["-hide_banner", "-nostdin"] + cut + ["-map", "0:a:0", "-af", select + clean + target + ":print_format=json", "-f", "null", "-"])
        var filter = target
        if let a = r.err.lastIndex(of: "{"), let b = r.err.lastIndex(of: "}"), a < b, let j = try? JSONDecoder().decode([String: String].self, from: Data(r.err[a...b].utf8)),
           let i = j["input_i"], Double(i).map({ $0.isFinite && $0 > -60 }) == true, let tp = j["input_tp"], let lra = j["input_lra"], let th = j["input_thresh"], let off = j["target_offset"] {
            filter += ":measured_I=\(i):measured_TP=\(tp):measured_LRA=\(lra):measured_thresh=\(th):offset=\(off):linear=true"
        } else { filter = "anull" } // silent audio cannot be normalised
        let fade = "afade=t=in:d=0.02,afade=t=out:st=\(String(format: "%.4f", max(0, job.duration - 0.06))):d=0.06,apad=whole_dur=\(d)"
        if job.settings.mixesSound {
            let voice = video.deletingLastPathComponent().appending(path: "voice.wav")
            try await ffmpeg(cut + ["-map", "0:a:0", "-af", "\(select)\(clean)\(filter),alimiter=limit=0.8:level=false,aresample=48000,\(cover)\(fade)", "-t", d, "-ac", "2", "-c:a", "pcm_f32le", voice.path])
            return try await mixed(job, voice: voice, video: video, to: out)
        }
        try await ffmpeg(["-i", video.path] + cut + ["-map", "0:v:0", "-map", "1:a:0", "-c:v", "copy", "-af", "\(select)\(clean)\(filter),alimiter=limit=0.8:level=false,aresample=48000,\(cover)\(fade)", "-t", d, "-c:a", "aac", "-b:a", "192k", "-ac", "2", "-movflags", "+faststart", out.path])
    }

    /// Adds music and effects under the clip's own sound.
    private static func mixed(_ job: RenderJob, voice: URL?, video: URL, to out: URL) async throws {
        let tmp = video.deletingLastPathComponent(), wav = tmp.appending(path: "mix.wav"), s = job.settings
        var c = Composition(); c.width = s.size.width; c.height = s.size.height; c.fps = s.fps
        c.sound.voice = voice; c.sound.voiceLevel = s.voiceLevel; c.sound.music = s.music; c.sound.musicFile = s.musicFile; c.sound.musicLevel = s.musicLevel; c.sound.effects = job.cues
        try await Mixer.mix(c, to: wav, in: tmp, duration: job.duration, loudness: s.loudness)
        try await ffmpeg(["-i", video.path, "-i", wav.path, "-map", "0:v:0", "-map", "1:a:0", "-c:v", "copy", "-t", String(format: "%.4f", job.duration), "-c:a", "aac", "-b:a", "192k", "-ac", "2", "-movflags", "+faststart", out.path])
    }

    /// A frame a moment into the clip, after any caption animation has settled.
    public static func thumbnail(_ clip: URL, to jpg: URL, at t: Double) async throws {
        try await ffmpeg(["-ss", String(format: "%.3f", t), "-i", clip.path, "-frames:v", "1", "-vf", "scale=540:-2", "-q:v", "3", "-update", "1", jpg.path])
    }
}
