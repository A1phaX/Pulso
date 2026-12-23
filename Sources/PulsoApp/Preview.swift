import AVFoundation
import Observation
import PulsoKit
import SwiftUI

/// Plays a clip straight from the source with the export's own camera path and caption drawing.
@MainActor @Observable final class PreviewPlayer {
    let player = AVPlayer()
    private(set) var playing = false
    private(set) var planning = false
    private(set) var unplayable = false
    private(set) var job: RenderJob?
    private(set) var camera = CameraPath(x: [0.5], y: [0.5], tracked: 0)
    @ObservationIgnored private(set) var captions: CaptionRenderer?
    @ObservationIgnored private(set) var title: TitleRenderer?
    @ObservationIgnored private(set) var steps: [Double] = []
    @ObservationIgnored private var centre = 0.2
    @ObservationIgnored private var jumping = false
    @ObservationIgnored private var plan: Task<Void, Never>?
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var watch: NSKeyValueObservation?
    @ObservationIgnored private(set) var logo: CGImage?
    @ObservationIgnored private var logoFile: URL?
    @ObservationIgnored private(set) var films: [URL: Sticker.Film] = [:]
    /// Bumped to redraw the surface when something other than time changes.
    private(set) var revision = 0

    var time: Double { player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0 }
    var length: Double { job?.duration ?? 0 }
    /// How light the clip is, for the Dark look.
    var light: Double?
    var clipTime: Double { job?.clipTime(time) ?? 0 }

    func load(_ j: RenderJob) {
        stop(); job = j
        if url != j.source {
            url = j.source; let item = AVPlayerItem(url: j.source); unplayable = false
            watch = item.observe(\.status) { [weak self] i, _ in let bad = i.status == .failed; Task { @MainActor in self?.unplayable = bad } }
            player.replaceCurrentItem(with: item)
        }
        dress(j); seek(0)
        camera = CameraPath(x: [0.5], y: [0.5], tracked: 0); plan?.cancel(); light = nil
        planning = j.settings.framing.tracks
        plan = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250)) // skip clips that are only being passed over
            guard !Task.isCancelled else { return }
            let work = Task.detached(priority: .userInitiated) { try ClipRenderer.camera(j) }
            let level = await Task.detached(priority: .userInitiated) { (try? Grade.light(j.source, j.info, start: j.start, span: j.span)) ?? nil }.value
            guard !Task.isCancelled else { work.cancel(); return }
            self?.light = level; self?.revision += 1
            let c = await withTaskCancellationHandler { try? await work.value } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled else { return }
            if let c { self.camera = c }; self.planning = false; self.revision += 1
            await self.place()
        }
    }
    /// Finds the title's spot the way the export does. Only needed when its position is automatic.
    private func place() async {
        guard let j = job, !j.title.isEmpty, j.settings.title.position == nil else { return }
        let path = camera, work = Task.detached(priority: .userInitiated) { try TitlePlacer.centre(j, path: path) }
        if let c = await withTaskCancellationHandler(operation: { try? await work.value }, onCancel: { work.cancel() }), !Task.isCancelled { centre = c; drawTitle() }
    }
    private func drawTitle() {
        guard let j = job else { return }
        title = j.title.isEmpty ? nil : TitleRenderer(j.title, style: j.settings.title, canvas: CGSize(width: j.settings.size.width, height: j.settings.size.height), centre: centre)
        revision += 1
    }
    /// Applies new text or a new look without finding the faces again.
    func retitle(_ text: String, _ s: ExportSettings) {
        guard var j = job else { return }
        let moved = j.settings.title.position != s.title.position || j.settings.title.size != s.title.size || j.title.isEmpty
        j.title = s.titles ? text : ""; j.settings.title = s.title; j.settings.titles = s.titles; job = j; drawTitle()
        if moved, !planning { Task { await place() } }
    }
    func restyle(_ s: ExportSettings) {
        guard var j = job else { return }
        j.settings.style = s.style; j.settings.captions = s.captions; j.settings.grade = s.grade; j.settings.pulse = s.pulse; j.settings.beat = s.beat; j.settings.glide = s.glide; job = j; steps = j.steps; drawTitle()
        captions = s.captions ? CaptionRenderer(words: j.clipWords, style: s.style, canvas: CGSize(width: s.size.width, height: s.size.height)) : nil
        revision += 1
    }
    /// Where the captions are right now, as shares of the picture from its top left.
    var captionBox: CGRect? {
        guard let j = job, j.settings.captions, var r = captions?.box(at: clipTime) else { return nil }
        let n = Int(max(0, time - j.start) * Double(j.settings.fps)), whole = (camera.visit(n) == nil && camera.isWide(n)) || j.settings.framing == .blur || j.settings.framing == .original
        if camera.facecam == nil, camera.pieces?.isEmpty ?? true { r.origin.y += j.drop(whole: whole) }
        return r
    }
    /// Logo, emoji, covered words and the person's own pictures.
    func dress(_ j: RenderJob) {
        guard job != nil else { return }
        job?.stickers = j.stickers; job?.settings.extras = j.settings.extras; job?.title = j.title
        if logoFile != j.settings.extras.logo { logoFile = j.settings.extras.logo; logo = logoFile.flatMap(Sticker.Film.init)?.at(0) }
        let used = Set(j.stickers.compactMap(\.picture)); films = films.filter { used.contains($0.key) }; for u in used where films[u] == nil { films[u] = Sticker.Film(u) }
        restyle(j.settings)
    }
    /// New words or a new place for the picture, without finding the faces again.
    func reword(_ j: RenderJob) { guard job != nil else { return }; job?.words = j.words; job?.skips = j.skips; if let k = job { restyle(k.settings) } }
    func place(_ p: Candidate.Placement) {
        guard let j = job else { return }
        plan?.cancel(); planning = false; camera = ClipRenderer.placed(p, j.info, j.settings.size); revision += 1
    }
    func step(_ n: Int) { stop(); player.currentItem?.step(byCount: n); revision += 1; Task { try? await Task.sleep(for: .milliseconds(60)); revision += 1 } }
    func seek(_ t: Double) { if let j = job { player.seek(to: CMTime(seconds: j.sourceTime(t), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in Task { @MainActor in self?.revision += 1 } } } }
    func toggle() { if playing { stop() } else { if clipTime >= length - 0.05 { seek(0) }; player.play(); playing = true } }
    func stop() { player.pause(); playing = false }
    func reachedEnd() {
        guard playing, let j = job else { return }
        if time >= j.end { stop() } else if let t = j.resume(time), !jumping {
            jumping = true
            player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in Task { @MainActor in self?.jumping = false } }
        }
    }
}

struct PreviewSurface: NSViewRepresentable {
    let player: PreviewPlayer
    func makeNSView(context: Context) -> SurfaceView { SurfaceView(player) }
    func updateNSView(_ v: SurfaceView, context: Context) { _ = player.revision; v.draw() }

    final class SurfaceView: NSView {
        let model: PreviewPlayer, video = AVPlayerLayer(), back = AVPlayerLayer(), text = CALayer(), head = CALayer(), camera = AVPlayerLayer(), top = CALayer(), stage = CALayer(), parts = CALayer(), scene = CALayer()
        private let mark = CALayer(), own = CALayer()
        private var graded = Grade.natural
        private var link: CADisplayLink?
        init(_ m: PreviewPlayer) {
            model = m; super.init(frame: .zero); wantsLayer = true; layer?.masksToBounds = true; layer?.backgroundColor = .black
            video.player = m.player; video.videoGravity = .resize; back.player = m.player; back.videoGravity = .resizeAspectFill
            back.opacity = 0.45; layerUsesCoreImageFilters = true; back.filters = [CIFilter(name: "CIGaussianBlur", parameters: ["inputRadius": 18])!]; back.masksToBounds = true
            text.contentsGravity = .resize; head.contentsGravity = .resize; head.masksToBounds = true; top.masksToBounds = true; stage.masksToBounds = true; camera.player = m.player; camera.videoGravity = .resize; top.addSublayer(camera); stage.addSublayer(video)
            [back, stage, top, parts].forEach { scene.addSublayer($0) }; mark.contentsGravity = .resize; [scene, own, mark, text, head].forEach { layer?.addSublayer($0) }
        }
        required init?(coder: NSCoder) { fatalError() }
        override func viewDidMoveToWindow() { link?.invalidate(); link = nil; if window != nil { link = displayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common) } }
        override func layout() { super.layout(); draw() }
        @objc func tick() { if model.playing { model.reachedEnd(); draw() } }

        func draw() {
            guard let j = model.job, bounds.width > 1 else { return }
            CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
            let w = Double(j.info.width), h = Double(j.info.height), t = model.clipTime, n = Int(max(0, model.time - j.start) * Double(j.settings.fps)), visit = model.camera.visit(n), wide = visit == nil && model.camera.isWide(n), whole = wide || j.settings.framing == .blur || j.settings.framing == .original
            let k = whole ? min(bounds.width / w, bounds.height / h) : max(bounds.width / w, bounds.height / h), vw = w * k, vh = h * k
            let (cx, cy) = model.camera.at(n)
            let x = whole ? (bounds.width - vw) / 2 : min(0, max(bounds.width - vw, bounds.width / 2 - cx * vw)), y = whole ? (bounds.height - vh) / 2 : min(0, max(bounds.height - vh, bounds.height / 2 - (1 - cy) * vh))
            let pieces = visit?.pieces ?? (wide && model.camera.facecam == nil ? [] : model.camera.pieces ?? []), cam = visit?.camera ?? model.camera.facecam
            let near = pieces.isEmpty && model.camera.facecam == nil && !wide ? j.closeness(t, model.steps) : 1
            scene.transform = CATransform3DIdentity; scene.frame = bounds
            if near > 1 { scene.transform = CATransform3DTranslate(CATransform3DMakeScale(near, near, 1), 0, -bounds.height * 0.08 * (near - 1) / near, 0) }
            let colour = j.settings.grade.eased(for: model.light)
            if graded != colour { // vignette and grain are left to the export. Layers filter in linear light, the export in display values, so the curve is put around them
                graded = colour; let g = graded
                scene.filters = g.isNatural ? nil : [CIFilter(name: "CILinearToSRGBToneCurve")!, CIFilter(name: "CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 6500 - g.warmth * 1900, y: 0)])!, CIFilter(name: "CIColorControls", parameters: ["inputBrightness": g.brightness, "inputContrast": g.contrast, "inputSaturation": g.saturation])!, CIFilter(name: "CISRGBToneCurveToLinear")!]
            }
            while (parts.sublayers?.count ?? 0) < pieces.count { let hold = CALayer(), v = AVPlayerLayer(player: model.player); v.videoGravity = .resize; hold.masksToBounds = true; hold.addSublayer(v); parts.addSublayer(hold) }
            parts.frame = bounds; parts.isHidden = pieces.isEmpty; stage.isHidden = !pieces.isEmpty
            for (i, hold) in (parts.sublayers ?? []).enumerated() {
                guard i < pieces.count else { hold.isHidden = true; continue }
                var p = pieces[i]; if p.from == cam { p.from = Facecam.near(p.from, j.punch(t)) }
                let r = CGRect(x: p.to.minX * bounds.width, y: (1 - p.to.maxY) * bounds.height, width: p.to.width * bounds.width, height: p.to.height * bounds.height)
                let k = max(r.width / (p.from.width * w), r.height / (p.from.height * h))
                hold.isHidden = false; hold.frame = r
                hold.sublayers?.first?.frame = CGRect(x: r.width / 2 - p.from.midX * w * k, y: r.height / 2 - (1 - p.from.midY) * h * k, width: w * k, height: h * k)
            }
            if !pieces.isEmpty { top.isHidden = true } else if let cam = model.camera.facecam {
                let p = Facecam.panels(bounds.size)
                stage.frame = p.game; top.frame = p.camera; top.isHidden = false
                let g = max(p.game.height / h, p.game.width / w), c = max(p.camera.width / (cam.width * w), p.camera.height / (cam.height * h))
                video.frame = CGRect(x: (p.game.width - w * g) / 2, y: (p.game.height - h * g) / 2, width: w * g, height: h * g)
                camera.frame = CGRect(x: p.camera.width / 2 - cam.midX * w * c, y: p.camera.height / 2 - (1 - cam.midY) * h * c, width: w * c, height: h * c)
            } else {
                stage.frame = bounds; top.isHidden = true
                video.frame = CGRect(x: x, y: y, width: vw, height: vh)
            }
            back.isHidden = j.settings.framing != .blur && !wide && pieces.isEmpty; back.zPosition = -1; if !pieces.isEmpty { back.isHidden = pieces.reduce(0) { $0 + $1.to.width * $1.to.height } > 0.985 }; back.frame = bounds; text.frame = bounds.offsetBy(dx: 0, dy: pieces.isEmpty && model.camera.facecam == nil ? -bounds.height * j.drop(whole: whole) : 0)
            let e = j.settings.extras
            if let l = model.logo { mark.isHidden = false; mark.contents = l; mark.opacity = Float(e.logoOpacity); mark.frame = e.place(CGSize(width: l.width, height: l.height), bounds) } else { mark.isHidden = true }
            while (own.sublayers?.count ?? 0) < j.stickers.count { let l = CALayer(); l.contentsGravity = .resize; own.addSublayer(l) }
            for (i, l) in (own.sublayers ?? []).enumerated() {
                guard i < j.stickers.count, let u = j.stickers[i].picture, let f = model.films[u], t >= j.clipTime(j.stickers[i].at), t < j.clipTime(j.stickers[i].at) + j.stickers[i].seconds else { l.isHidden = true; continue }
                let s = j.stickers[i], g = f.at(t - j.clipTime(s.at)), ww = bounds.width * s.size, hh = ww * CGFloat(g.height) / CGFloat(g.width)
                l.isHidden = false; l.contents = g; l.frame = CGRect(x: bounds.width * s.x - ww / 2, y: bounds.height * (1 - s.y) - hh / 2, width: ww, height: hh)
            }
            text.contents = model.captions?.image(at: t)
            if let h = model.title, let p = h.pose(at: t) {
                let k = bounds.width / h.canvas.width, r = h.frame
                head.isHidden = false; head.contents = h.image; head.opacity = Float(p.alpha)
                head.contentsRect = CGRect(x: 0, y: 0, width: p.reveal, height: 1)
                let w = r.width * p.scale, hh = r.height * p.scale
                head.frame = CGRect(x: (r.midX - w / 2) * k, y: (r.midY - hh / 2 + p.dy) * k, width: w * k * p.reveal, height: hh * k)
            } else { head.isHidden = true }
        }
    }
}
