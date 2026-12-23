import AVKit
import PulsoKit
import SwiftUI
import UniformTypeIdentifiers

/// A video made from words, with pictures of one's own if wanted. Every sample is a real frame of the video it stands for.
@MainActor @Observable final class CreateModel {
    var brief = Brief()
    var samples: [String: CGImage] = [:]
    var working: Double?
    var note: String?
    var problem: String?
    var made: URL?
    let reference = ReferenceModel()
    let own = OwnStyle()
    var asking = false
    var shaping = false
    private var task: Task<Void, Never>?
    static let styles = CreativeStyle.all + [.reverent]
    var ready: Bool { !brief.isEmpty && working == nil }

    /// Draws one frame per style with the person's own words.
    func sample() async {
        var b = brief; b.voice = nil; b.style = nil
        if b.isEmpty { b.words = "Your words go here" }
        try? await Task.sleep(for: .milliseconds(500))
        let reading = await Director.read(b, model: nil)
        for s in ([reference.style].compactMap { $0 } + Self.styles) {
            if Task.isCancelled { return }
            let i = await Self.draw(b, reading, s)
            if Task.isCancelled { return }
            if let i { samples[s.name] = i }
        }
    }
    /// The person's own style is drawn apart, so moving a slider does not draw every other style again.
    func sampleOwn() async {
        var b = brief; b.voice = nil; b.style = nil
        if b.isEmpty { b.words = "Your words go here" }
        try? await Task.sleep(for: .milliseconds(250)); if Task.isCancelled { return }
        let i = await Self.draw(b, await Director.read(b, model: nil), own.style)
        if !Task.isCancelled, let i { own.sample = i }
    }
    private static func draw(_ brief: Brief, _ reading: Director.Reading, _ s: CreativeStyle) async -> CGImage? {
            await Task.detached(priority: .utility) { () -> CGImage? in
                guard let c = try? await Director.compose(brief, reading: reading, style: s), let k = try? await Composer(c) else { return nil }
                let t = c.texts.first.map { $0.start + ($0.end - $0.start) * 0.72 } ?? c.duration / 2
                guard let whole = try? k.still(at: t) else { return nil }
                let w = 520, h = whole.height * w / whole.width
                guard let x = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return whole }
                x.interpolationQuality = .high; x.draw(whole, in: CGRect(x: 0, y: 0, width: w, height: h)); return x.makeImage()
            }.value
    }
    func make() {
        working = 0; problem = nil; note = nil; made = nil
        var b = brief; let borrowed = b.style == ReferenceModel.name ? reference.style : b.style == OwnStyle.name ? own.style : nil; if borrowed != nil { b.style = nil }
        let brief = b
        task = Task { [b = brief] in
            do {
                let r = await Director.read(b), c = try await Director.compose(b, reading: r, style: borrowed ?? CreativeStyle.named(b.style ?? r.style))
                let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies/PULSO/Created"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let first = b.words.split(whereSeparator: \.isWhitespace).prefix(6).joined(separator: " "), name = Pipeline.safeName(first.isEmpty ? "Video" : first)
                var out = folder.appending(path: name + ".mp4"), n = 2
                while FileManager.default.fileExists(atPath: out.path) { out = folder.appending(path: "\(name) \(n).mp4"); n += 1 } // an earlier video is never written over
                try await Composer.render(c, to: out) { [weak self] f in Task { @MainActor in if self?.working != nil { self?.working = f } } }
                made = out; note = ([borrowed.map { $0.about + "." } ?? (b.style == nil ? "\(r.style). \(r.why)" : "")] + c.notes).filter { !$0.isEmpty }.joined(separator: " ")
            } catch is CancellationError {} catch { problem = error.localizedDescription }
            working = nil
        }
    }
    func stop() { task?.cancel() }
    func choose(_ t: [UTType], many: Bool) -> [URL]? { let p = NSOpenPanel(); p.allowedContentTypes = t; p.allowsMultipleSelection = many; return p.runModal() == .OK ? p.urls : nil }
    func choosePictures() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.allowsMultipleSelection = true
        if p.runModal() == .OK { brief.pictures = p.urls }
    }
}

struct CreateView: View {
    @Environment(AppModel.self) var app
    @State private var m = CreateModel()
    @State private var player: AVPlayer?
    @State private var poster: CGImage?
    private struct Key: Hashable { var words: String, source: String, pictures: [URL], aspect: AspectRatio, seed: Int, reference: CreativeStyle? }
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                Button { m.stop(); app.screen = .home } label: { Label("Projects", systemImage: "chevron.left") }.buttonStyle(QuietButton())
                Text("A video from your words").font(.pulso(30, .heavy)).fixedSize(horizontal: false, vertical: true)
                ScrollView { VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Words").font(.pulso(13, .bold))
                    TextEditor(text: $m.brief.words).font(.pulso(16)).scrollContentBackground(.hidden).padding(10).frame(height: 170).background(Ink.panel, in: RoundedRectangle(cornerRadius: 10)).accessibilityLabel("Words")
                    Text("They appear exactly as you write them.").font(.pulso(12)).foregroundStyle(Ink.soft)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Who said it").font(.pulso(13, .bold))
                    TextField("Optional", text: $m.brief.source).textFieldStyle(.plain).font(.pulso(15)).padding(10).background(Ink.panel, in: RoundedRectangle(cornerRadius: 10)).accessibilityLabel("Who said it")
                }
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                    GridRow { label("Pictures"); HStack { Button(m.brief.pictures.isEmpty ? "Choose your own" : "\(m.brief.pictures.count) chosen") { m.choosePictures() }.buttonStyle(QuietButton()); if !m.brief.pictures.isEmpty { Button("Remove") { m.brief.pictures = [] }.buttonStyle(QuietButton()) } } }
                    GridRow { label("Footage"); own(m.brief.videos.isEmpty ? "Choose your own" : "\(m.brief.videos.count) chosen", !m.brief.videos.isEmpty, { m.brief.videos = m.choose([.movie, .video], many: true) ?? m.brief.videos }) { m.brief.videos = [] } }
                    GridRow { label("Voice"); own(m.brief.voice?.lastPathComponent ?? "Choose a recording", m.brief.voice != nil, { m.brief.voice = m.choose([.audio], many: false)?.first ?? m.brief.voice }) { m.brief.voice = nil } }
                    GridRow { label("Music"); Picker("Music", selection: Binding(get: { m.brief.musicFile != nil ? "file" : { if case .mood(let x) = m.brief.music { return x.rawValue }; return m.brief.music == .none ? "none" : "auto" }() }, set: { v in
                        if v == "file" { if let f = m.choose([.audio], many: false)?.first { m.brief.musicFile = f }; return }
                        m.brief.musicFile = nil; m.brief.music = v == "auto" ? .automatic : v == "none" ? .none : MusicMood(rawValue: v).map { .mood($0) } ?? .automatic
                    })) { Text("Match the words").tag("auto"); Text("None").tag("none"); Divider(); ForEach(MusicMood.allCases, id: \.rawValue) { Text($0.rawValue.capitalized).tag($0.rawValue) }; Divider(); Text(m.brief.musicFile?.lastPathComponent ?? "Your own file").tag("file") }.labelsHidden().frame(maxWidth: 190) }
                    GridRow { label("Effects"); Toggle("Sound effects", isOn: $m.brief.effects).toggleStyle(.switch).controlSize(.small).labelsHidden() }
                    GridRow { label("Colour"); Picker("Colour", selection: $m.brief.grade) { Text("Match the style").tag(String?.none); ForEach(Grade.presets, id: \.name) { Text($0.name).tag(String?.some($0.name)) } }.labelsHidden().fixedSize() }
                    GridRow { label("Length"); Picker("Length", selection: $m.brief.duration) { Text("As the words need").tag(Double?.none); ForEach([10.0, 15, 20, 30, 45, 60, 90], id: \.self) { Text("\(Int($0)) seconds").tag(Double?.some($0)) } }.labelsHidden().fixedSize() }
                    GridRow { label("Shape"); Picker("Shape", selection: $m.brief.aspect) { ForEach(AspectRatio.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().fixedSize() }
                    GridRow { label("Pace"); Picker("Pace", selection: $m.brief.pace) { ForEach(Pace.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().fixedSize() }
                }
                } }.scrollIndicators(.automatic)
                if let p = m.problem { Text(p).font(.pulso(13)).foregroundStyle(Ink.alert).fixedSize(horizontal: false, vertical: true) }
                if let w = m.working {
                    HStack(spacing: 12) { ProgressView(value: w); Button("Stop") { m.stop() }.buttonStyle(QuietButton()) }
                } else {
                    HStack(spacing: 10) { Button("Make video") { m.make() }.buttonStyle(MainButton()).disabled(!m.ready); Button("Change backgrounds") { m.brief.seed += 1 }.buttonStyle(QuietButton()) }
                }
            }.padding(.horizontal, 32).padding(.top, 48).padding(.bottom, 32).frame(width: 370, alignment: .leading)
            Group {
                if let u = m.made {
                    VStack(spacing: 16) {
                        MoviePlayer(player: player).overlay {
                            // The first frame is still empty, so a frame with the words stands in until it plays.
                            if let poster { Button { self.poster = nil; player?.play() } label: {
                                Image(decorative: poster, scale: 1).resizable().overlay(alignment: .bottom) { Image(systemName: "play.fill").font(.system(size: 26)).foregroundStyle(.white).padding(22).background(.black.opacity(0.55), in: Circle()).padding(.bottom, 44) }
                            }.buttonStyle(.plain).accessibilityLabel("Play the finished video") }
                        }.aspectRatio(CGFloat(m.brief.aspect.size.width) / CGFloat(m.brief.aspect.size.height), contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
                        if let n = m.note, !n.isEmpty { Text(n).font(.pulso(13)).foregroundStyle(Ink.soft).multilineTextAlignment(.center).frame(maxWidth: 460) }
                        HStack { Button("Back to styles") { m.made = nil }.buttonStyle(QuietButton()); Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(QuietButton()) }
                    }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if m.asking {
                    ReferenceView(r: m.reference, sample: m.samples[ReferenceModel.name], shape: CGFloat(m.brief.aspect.size.width) / CGFloat(m.brief.aspect.size.height), use: { m.brief.style = ReferenceModel.name; m.asking = false }, close: { m.asking = false })
                } else if m.shaping {
                    OwnStyleView(own: m.own, shape: CGFloat(m.brief.aspect.size.width) / CGFloat(m.brief.aspect.size.height), chosen: m.brief.style == OwnStyle.name, use: { m.brief.style = OwnStyle.name }, close: { m.shaping = false })
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 16)], spacing: 18) {
                            tile("Match the words", nil)
                            StyleTile(name: m.reference.dna == nil ? "Like another video" : "Like your reference", chosen: m.brief.style == ReferenceModel.name, action: { m.asking = true }) { _ in
                                Ink.raised.aspectRatio(CGFloat(m.brief.aspect.size.width) / CGFloat(m.brief.aspect.size.height), contentMode: .fit).overlay {
                                    if m.reference.dna != nil, let i = m.samples[ReferenceModel.name] { Image(decorative: i, scale: 1).resizable().scaledToFill() }
                                    else { Text("Choose a video whose\nstyle you like").font(.pulso(12, .semibold)).foregroundStyle(Ink.soft).multilineTextAlignment(.center) }
                                }.clipped()
                            }
                            StyleTile(name: "Your own", chosen: m.brief.style == OwnStyle.name, action: { m.shaping = true }) { _ in
                                Ink.raised.aspectRatio(CGFloat(m.brief.aspect.size.width) / CGFloat(m.brief.aspect.size.height), contentMode: .fit).overlay { if let i = m.own.sample { Image(decorative: i, scale: 1).resizable().scaledToFill() } }.clipped()
                            }.help("Choose the background, colours, lettering, movement and music yourself")
                            ForEach(CreateModel.styles, id: \.name) { tile($0.name, $0) }
                        }.padding(32)
                    }
                }
            }.background(Ink.panel)
        }
        .onAppear { if let b = app.brief { m.brief.pictures = b.pictures; m.brief.videos = b.videos; m.brief.voice = b.voice; app.brief = nil }; if app.startsWithReference { m.asking = true; app.startsWithReference = false } }
        .task(id: Key(words: m.brief.words, source: m.brief.source, pictures: m.brief.pictures, aspect: m.brief.aspect, seed: m.brief.seed, reference: m.reference.style)) { await m.sample() }
        .task(id: Key(words: m.brief.words, source: m.brief.source, pictures: m.brief.pictures, aspect: m.brief.aspect, seed: m.brief.seed, reference: m.own.style)) { await m.sampleOwn() }
        .onChange(of: m.made) { player?.pause(); poster = nil; player = m.made.map { AVPlayer(url: $0) } }
        .task(id: m.made) {
            guard let u = m.made else { return }
            let asset = AVURLAsset(url: u), g = AVAssetImageGenerator(asset: asset); g.maximumSize = CGSize(width: 1000, height: 1400)
            guard let long = try? await asset.load(.duration), let i = try? await g.image(at: CMTime(seconds: long.seconds * 0.25, preferredTimescale: 600)).image, m.made == u, player?.rate == 0 else { return }
            poster = i
        }
        .onDisappear { m.stop(); m.reference.stop(); player?.pause() }
    }
    func own(_ t: String, _ on: Bool, _ pick: @escaping () -> Void, _ clear: @escaping () -> Void) -> some View { HStack { Button(action: pick) { Text(t).lineLimit(1).truncationMode(.middle).frame(maxWidth: 130) }.buttonStyle(QuietButton()); if on { Button("Remove", action: clear).buttonStyle(QuietButton()) } } }
    func label(_ t: String) -> some View { Text(t).font(.pulso(13)).gridColumnAlignment(.leading) }
    func tile(_ name: String, _ s: CreativeStyle?) -> some View {
        StyleTile(name: name, chosen: m.brief.style == s?.name, action: { m.brief.style = s?.name }) { _ in
            Ink.raised.aspectRatio(CGFloat(m.brief.aspect.size.width) / CGFloat(m.brief.aspect.size.height), contentMode: .fit).overlay {
                if let s { if let i = m.samples[s.name] { Image(decorative: i, scale: 1).resizable().scaledToFill() } }
                else { Text("PULSO picks the\nstyle that fits").font(.pulso(12, .semibold)).foregroundStyle(Ink.soft).multilineTextAlignment(.center) }
            }.clipped()
        }.help(s?.about ?? "")
    }
}

/// SwiftUI's own VideoPlayer crashes in apps built outside Xcode, so this uses the Mac's player view directly.
struct MoviePlayer: NSViewRepresentable {
    let player: AVPlayer?
    func makeNSView(context: Context) -> AVPlayerView { let v = AVPlayerView(); v.controlsStyle = .inline; v.player = player; return v }
    func updateNSView(_ v: AVPlayerView, context: Context) { if v.player !== player { v.player = player } }
}
