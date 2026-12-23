import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import Vision

/// Finds what a game always keeps on screen, such as a kill feed, scoreboard, health or ammo, and works out a tall
/// picture that shows the action without cutting any of it. All rectangles are shares of the picture, origin top left.
public enum Protected {
    static let columns = 48, rows = 27

    /// Detail is judged on a small copy of the picture, ten points to a tile.
    static let wide = columns * 10, high = rows * 10

    /// One look at the picture: the direction of every clear edge (zero where there is none), and where text was read.
    /// Directions are kept at double the angle, so an outline counts as the same edge whether the game behind it is dark or bright.
    struct Look { var edges: [SIMD2<Float>]; var text: [CGRect]; var said: [String] = [] }

    // MARK: Finding

    /// Looks at moments spread over the clip.
    static func looks(_ src: URL, info: MediaInfo, start: Double, duration: Double, count: Int = 16) throws -> [Look] {
        let w = min(1920, info.width), h = info.height * w / max(1, info.width), step = max(0.4, duration / Double(count))
        let r = try FrameReader(src, start: start, duration: duration, width: w, height: h, fps: 1 / step)
        var out: [Look] = []
        while out.count < count, let b = try r.next() { try Task.checkCancellation(); out.append(try autoreleasepool { try look(b) }) }
        return out
    }
    static func look(_ b: CVPixelBuffer) throws -> Look {
        let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = false; r.minimumTextHeight = 0.015
        try VNImageRequestHandler(cvPixelBuffer: b, options: [:]).ask([r])
        let read = (r.results ?? []).filter { $0.topCandidates(1).first.map { $0.confidence >= 0.3 && $0.string.contains { $0.isLetter || $0.isNumber } } == true }
        return Look(edges: edges(b), text: read.map { CGRect(x: $0.boundingBox.minX, y: 1 - $0.boundingBox.maxY, width: $0.boundingBox.width, height: $0.boundingBox.height) }, said: read.map { $0.topCandidates(1)[0].string.lowercased() })
    }
    /// Reads the first plane, which holds brightness in the video format every frame is decoded to.
    static func edges(_ b: CVPixelBuffer) -> [SIMD2<Float>] {
        CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        var out = [SIMD2<Float>](repeating: .zero, count: wide * high)
        guard CVPixelBufferIsPlanar(b), let base = CVPixelBufferGetBaseAddressOfPlane(b, 0) else { return out }
        let p = base.assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRowOfPlane(b, 0), w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b)
        var small = [Float](repeating: 0, count: wide * high)
        for y in 0..<high { for x in 0..<wide {
            var sum = 0, n = 0
            for v in (y * h / high)..<max(y * h / high + 1, (y + 1) * h / high) { for u in (x * w / wide)..<max(x * w / wide + 1, (x + 1) * w / wide) { sum += Int(p[v * stride + u]); n += 1 } }
            small[y * wide + x] = Float(sum) / Float(n)
        } }
        for y in 1..<(high - 1) { for x in 1..<(wide - 1) {
            let i = y * wide + x, dx = small[i + 1] - small[i - 1], dy = small[i + wide] - small[i - wide], m = dx * dx + dy * dy
            if m > 24 * 24 { out[i] = SIMD2(dx * dx - dy * dy, 2 * dx * dy) / m }
        } }
        return out
    }

    /// The places that hold on-screen information for most of the clip.
    static func regions(_ looks: [Look]) -> [CGRect] {
        guard looks.count >= 6 else { return [] }
        let n = Double(looks.count), all = columns * rows
        // Outlines, bars and icons are drawn at the same point in the same direction, whatever moves behind or inside them.
        var lasting = [Int](repeating: 0, count: all)
        for y in 0..<high { for x in 0..<wide {
            var sum = SIMD2<Float>.zero; for l in looks { sum += l.edges[y * wide + x] }
            if (sum * sum).sum().squareRoot() >= Float(n) * 0.6 { lasting[y / 10 * columns + x / 10] += 1 }
        } }
        var fixed = lasting.map { $0 >= 7 }
        // When the camera itself stands still, the room has lasting edges too, and they say nothing.
        if Double(fixed.filter { $0 }.count) > Double(all) * 0.3 { fixed = [Bool](repeating: false, count: all) }
        let marked = (0..<all).map { i in
            let tile = CGRect(x: Double(i % columns) / Double(columns), y: Double(i / columns) / Double(rows), width: 1 / Double(columns), height: 1 / Double(rows))
            // The words of a kill feed change, but their place does not, so places are counted instead of words.
            // Their size does not change either. A big word, a title card and a page of text that cross the same spot at different times are no fixed information.
            let tall = looks.compactMap { l in l.text.filter { $0.intersects(tile) }.map(\.height).max() }.sorted(), usual = tall.isEmpty ? 0 : tall[tall.count / 2]
            return fixed[i] || Double(tall.filter { $0 > usual * 0.6 && $0 < usual * 1.6 }.count) / n >= 0.4
        }
        return groups(marked).filter { $0.count >= 2 }.map(bounds).filter { $0.width * $0.height <= 0.2 && !idle($0, looks) }.map { grown($0, looks) }
    }
    /// A box that ends in the middle of a word shows a torn word, so it grows to hold every word that keeps standing there.
    static func grown(_ r: CGRect, _ looks: [Look]) -> CGRect {
        let often = max(2, looks.count / 5), touching = looks.flatMap { l in l.text.filter { let o = $0.intersection(r); return !o.isNull && o.width * o.height > 0.15 * $0.width * $0.height } }
        let steady = touching.filter { t in touching.filter { abs($0.minX - t.minX) < 0.015 && abs($0.maxX - t.maxX) < 0.015 && abs($0.midY - t.midY) < 0.015 }.count >= often }
        let all = steady.reduce(r) { $0.union($1) }.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return all.width * all.height <= 0.2 ? all : r
    }
    /// What a player presses. A list of these helps the player and tells a viewer nothing.
    static let controls: Set<String> = ["rotate", "slope", "lock", "unlock", "position", "through", "stun", "spectate", "previous", "report", "interact", "sprint", "torch", "crouch", "jump", "reload", "aim", "melee", "press", "hold", "toggle", "sneak", "crawl", "walk", "inventory", "settings", "menu", "esc", "shift", "ctrl", "space", "tab", "lmb", "rmb", "flashlight", "emote", "leave", "options", "back", "select", "cancel", "drop", "push", "talk", "mute", "unmute", "chat", "spectate", "infinite", "gamepass", "shop", "buy", "store"]
    /// A list of keys, a label that never changes, or the bar of an app along the top. None of it is news to a viewer.
    static func idle(_ r: CGRect, _ looks: [Look]) -> Bool {
        let seen = looks.map { l in zip(l.text, l.said).filter { r.contains(CGPoint(x: $0.0.midX, y: $0.0.midY)) }.map(\.1) }, read = seen.filter { !$0.isEmpty }
        guard read.count >= 3 else { return r.maxY < 0.08 && r.maxX < 0.25 && !looks.isEmpty && looks.contains { !$0.said.isEmpty || !$0.text.isEmpty } }
        let sets = read.map { Set($0.joined(separator: " ").split { !$0.isLetter && !$0.isNumber }.map(String.init)) }
        let often = Dictionary(grouping: sets.flatMap { $0 }, by: { $0 }).filter { $0.value.count * 2 >= sets.count }.map(\.key)
        if often.filter({ controls.contains($0) }).count >= 2 { return true }
        // The same words every time. Two numbers are a score, and stay.
        let words = often.filter { $0.count > 2 }; guard words.count >= 2, often.filter({ $0.allSatisfy(\.isNumber) }).count < 2 else { return false }
        return sets.allSatisfy { s in s.filter { $0.count > 2 && !often.contains($0) }.count <= 1 }
    }
    /// Marked tiles that touch, allowing for one empty tile between them.
    static func groups(_ marked: [Bool]) -> [[Int]] {
        var left = Set(marked.indices.filter { marked[$0] }), out: [[Int]] = []
        while let first = left.min() {
            left.remove(first); var group = [first], k = 0
            while k < group.count {
                let c = group[k] % columns, r = group[k] / columns; k += 1
                for y in max(0, r - 2)...min(rows - 1, r + 2) { for x in max(0, c - 2)...min(columns - 1, c + 2) { if left.remove(y * columns + x) != nil { group.append(y * columns + x) } } }
            }
            out.append(group)
        }
        return out
    }
    private static func bounds(_ g: [Int]) -> CGRect {
        let c = g.map { $0 % columns }, r = g.map { $0 / columns }
        return CGRect(x: Double(c.min()!) / Double(columns), y: Double(r.min()!) / Double(rows), width: Double(c.max()! - c.min()! + 1) / Double(columns), height: Double(r.max()! - r.min()! + 1) / Double(rows))
    }

    // MARK: Laying out

    /// Parts of the source and where each goes in the finished picture.
    public struct Layout: Codable, Equatable, Sendable {
        public struct Piece: Codable, Equatable, Sendable { public var from: CGRect, to: CGRect }
        /// The first piece is the action. The others are information that the action's crop would have cut.
        public var pieces: [Piece]
    }
    public enum Choice: Equatable, Sendable {
        /// An ordinary crop cuts nothing that matters.
        case crop
        case split(Layout)
        /// Too much is spread over the screen, so only the whole picture keeps it all.
        case whole
    }

    /// `source` and `out` are width divided by height.
    static func choose(_ found: [CGRect], source: Double, out: Double) -> Choice {
        guard out < source else { return .crop } // the full width is visible
        func inside(_ r: CGRect, _ crop: CGRect) -> Bool { r.minX >= crop.minX - 0.004 && r.maxX <= crop.maxX + 0.004 }
        func action(_ height: Double) -> CGRect { let w = min(1, out / height / source); return CGRect(x: 0.5 - w / 2, y: 0, width: w, height: 1) }
        // Something across the middle, such as a scoreboard, stays where it is and the picture zooms out until it fits. Copied into
        // a row it would show twice.
        let middle = found.filter { $0.minX < 0.47 && $0.maxX > 0.53 && !inside($0, action(1)) }
        let reach = middle.map { max(0.5 - $0.minX, $0.maxX - 0.5) * 2 + 0.01 }.max() ?? 0, tallest = reach > 0 ? min(1, out / source / reach) : 1
        guard tallest >= 0.55 else { return .whole }
        var cut = found.filter { !inside($0, action(tallest)) }
        if cut.isEmpty, tallest == 1 { return .crop }
        // Text running across most of the picture cannot be moved into a row without becoming tiny.
        guard cut.count <= 6, cut.allSatisfy({ $0.width <= 0.5 }) else { return .whole }
        // A tiny icon next to a map is not worth a row that takes a fifth of the picture.
        if tallest == 1, cut.count > 1, let big = cut.max(by: { $0.width * $0.height < $1.width * $1.height }), corner(big, source: source, out: out) != nil,
           cut.allSatisfy({ $0 == big || ($0.height <= 0.065 && $0.width <= 0.12 && $0.width * $0.height * 5 <= big.width * big.height) }) { cut = [big] }
        for _ in 0..<3 {
            let above = cut.filter { $0.midY < 0.5 }.sorted { $0.minX < $1.minX }, below = cut.filter { $0.midY >= 0.5 }.sorted { $0.minX < $1.minX }
            guard let a = row(above, source: source, out: out), let b = row(below, source: source, out: out) else { return .whole }
            let height = min(tallest, 1 - a.height - b.height), crop = action(height), spare = max(0, 1 - a.height - b.height - height)
            // Rows make the action shorter, so its crop is wider and may now hold some of the pieces by itself.
            let still = cut.filter { !inside($0, crop) }
            if still.count < cut.count { cut = still; if cut.isEmpty, tallest == 1 { return .crop }; continue }
            guard height >= 0.55 else { return .whole }
            if tallest == 1, cut.count == 1, let only = corner(cut[0], source: source, out: out) { return .split(Layout(pieces: [Layout.Piece(from: action(1), to: CGRect(x: 0, y: 0, width: 1, height: 1)), only])) }
            let main = Layout.Piece(from: middle.isEmpty ? aside(crop, cut, found) : crop, to: CGRect(x: 0, y: a.height + spare / 2, width: 1, height: height))
            return .split(Layout(pieces: [main] + a.pieces + b.pieces.map { Layout.Piece(from: $0.from, to: $0.to.offsetBy(dx: 0, dy: a.height + height + spare)) }))
        }
        return .whole
    }
    /// Moves the action a little to the side when its edge would show a scrap of something that has a row of its own.
    static func aside(_ crop: CGRect, _ moved: [CGRect], _ found: [CGRect]) -> CGRect {
        let left = moved.filter { $0.minX < crop.minX && $0.maxX > crop.minX }.map { $0.maxX - crop.minX + 0.005 }.max() ?? 0
        let right = moved.filter { $0.maxX > crop.maxX && $0.minX < crop.maxX }.map { crop.maxX - $0.minX + 0.005 }.max() ?? 0
        guard (left > 0) != (right > 0), max(left, right) <= 0.1 else { return crop }
        let n = crop.offsetBy(dx: left - right, dy: 0); guard n.minX >= 0, n.maxX <= 1 else { return crop }
        let kept = found.filter { f in !moved.contains(f) && f.minX >= crop.minX - 0.004 && f.maxX <= crop.maxX + 0.004 }
        return kept.allSatisfy { $0.minX >= n.minX - 0.004 && $0.maxX <= n.maxX + 0.004 } ? n : crop
    }
    /// One narrow piece, such as a map, lies over a corner of a full-height picture. A row of its own would be mostly empty.
    /// It keeps clear of the opening title above, of the captions in the middle and of the app's own buttons at the bottom right.
    static func corner(_ p: CGRect, source: Double, out: Double) -> Layout.Piece? {
        let per = out / source, k = min(3.2, 0.42 / p.width, 0.19 / (p.height * per)), w = p.width * k, h = p.height * k * per
        guard k >= 1.25, w <= 0.42 else { return nil }
        let x = p.midX < 0.5 || p.midY >= 0.5 ? 0.04 : 0.96 - w
        return Layout.Piece(from: p, to: CGRect(x: x, y: p.midY < 0.5 ? 0.2 : 0.8 - h, width: w, height: h))
    }
    /// Pieces side by side in the order they have on screen, as large as fits. Nil when they would be too small to read.
    static func row(_ r: [CGRect], source: Double, out: Double) -> (pieces: [Layout.Piece], height: Double)? {
        guard !r.isEmpty else { return ([], 0) }
        let gap = 0.03, margin = 0.04, room = 1 - margin * 2 - gap * Double(r.count - 1), most = 0.2
        // How wide a piece of the source becomes in the finished picture, for each unit of its width in the source.
        let tall = r.map(\.height).max()!, perHeight = out / source // height share in the output for the same enlargement
        let k = min(room / r.map(\.width).reduce(0, +), most / (tall * perHeight), 3.2)
        // At 1 the piece is as large as in the full picture squeezed to this width, where game text is already hard to read.
        guard k >= 1.25 else { return nil }
        let height = tall * k * perHeight + 0.02, used = r.map(\.width).reduce(0, +) * k
        let space = r.count > 1 ? (1 - margin * 2 - used) / Double(r.count - 1) : 0
        var x = r.count > 1 ? margin : (1 - used) / 2, placed: [Layout.Piece] = []
        for p in r { let w = p.width * k, h = p.height * k * perHeight; placed.append(.init(from: p, to: CGRect(x: x, y: (height - h) / 2, width: w, height: h))); x += w + space }
        return (placed, height)
    }

    /// The finished layout for a clip, or nil when the usual framing already shows everything. `whole` asks for the full picture.
    /// With a player's camera the game has only the panel below it, and what lies on top of the camera picture belongs to the camera.
    static func plan(_ found: [CGRect], camera: CGRect?, source: Double, out: CGSize, share: Double = Facecam.share, below: Bool = false) -> (pieces: [Layout.Piece]?, whole: Bool) {
        let full = out.width / out.height
        guard let cam = camera else {
            switch choose(found, source: source, out: full) { case .crop: return (nil, false); case .whole: return (nil, true); case .split(let l): return (l.pieces, false) }
        }
        let top = share, around = cam.insetBy(dx: -0.03, dy: -0.05) // cameras often have a drawn frame
        let loose = found.filter { let o = $0.intersection(around); return o.isNull || o.width * o.height < $0.width * $0.height * 0.3 }
        guard case .split(let l) = choose(loose, source: source, out: full / (1 - top)) else { return (nil, false) }
        return ([Layout.Piece(from: cam, to: CGRect(x: 0, y: below ? 1 - top : 0, width: 1, height: top))] + l.pieces.map {
            Layout.Piece(from: $0.from, to: CGRect(x: $0.to.minX, y: (below ? 0 : top) + $0.to.minY * (1 - top), width: $0.to.width, height: $0.to.height * (1 - top)))
        }, false)
    }

    /// For checking on real footage: what was found, and a picture of the finished layout when `picture` is given.
    public static func report(_ file: URL, from: Double, seconds: Double, picture: URL? = nil) async throws -> String {
        let info = try await probe(file), l = try looks(file, info: info, start: from, duration: seconds), found = regions(l)
        var s = ExportSettings(); s.titles = false; s.captions = false
        var job = RenderJob(source: file, info: info, start: from, end: from + seconds, words: [], settings: s); job.protects = true
        let path = try ClipRenderer.camera(job)
        func show(_ r: CGRect) -> String { String(format: "x %.2f to %.2f, y %.2f to %.2f", r.minX, r.maxX, r.minY, r.maxY) }
        if let picture {
            let r = try FrameReader(file, start: from + seconds / 2, duration: 1, width: info.width, height: info.height, fps: 1)
            if let b = try r.next() {
                let img = ClipRenderer.compose(CIImage(cvPixelBuffer: b), path.isWide(0) ? .blur : .speaker, path.at(Int(seconds * 15)), ClipRenderer.visibleFraction(info, .vertical), CGRect(x: 0, y: 0, width: 1080, height: 1920), facecam: path.facecam, pieces: path.pieces)
                try ClipRenderer.context.writePNGRepresentation(of: img, to: picture, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            }
        }
        return "\(l.count) looks, \(found.count) fixed places\n" + found.map { "  " + show($0) }.joined(separator: "\n") + "\nCamera: \(path.facecam.map(show) ?? "none"). Plan: "
            + (path.pieces.map { "keep them:\n" + $0.map { "  \(show($0.from))  goes to  \(show($0.to))" }.joined(separator: "\n") } ?? (path.wide.isEmpty ? "usual framing" : "whole picture"))
    }
}
