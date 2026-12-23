import AVFoundation
import PulsoKit
import SwiftUI
import UniformTypeIdentifiers

/// A look a channel keeps: captions, title, logo and outro under one name.
struct BrandKit: Codable, Hashable, Identifiable { var name: String; var style: CaptionStyle; var title: TitleStyle; var extras: Extras; var id: String { name } }
/// Where one channel's camera sits, so it only has to be pointed out once.
struct CameraLayout: Codable, Hashable { var box: CGRect, share: Double, below: Bool }

extension AppModel {
    private var kitFile: URL { store.home.appending(path: "brand-kits.json") }
    private var layoutFile: URL { store.home.appending(path: "camera-layouts.json") }
    var kits: [BrandKit] { get { _ = kitChanges; return (try? JSONDecoder().decode([BrandKit].self, from: Data(contentsOf: kitFile))) ?? [] } }
    private func write(_ k: [BrandKit]) { do { try JSONEncoder().encode(k).write(to: kitFile, options: .atomic); kitChanges += 1 } catch { problem = "The brand kit could not be saved: \(error.localizedDescription)" } }
    func saveKit(_ name: String) { let n = name.trimmingCharacters(in: .whitespaces); guard !n.isEmpty else { return }; let s = session.settings; write(kits.filter { $0.name != n } + [BrandKit(name: n, style: s.style, title: s.title, extras: s.extras)]) }
    func deleteKit(_ k: BrandKit) { write(kits.filter { $0 != k }) }
    /// The camera's place belongs to the recording, so it stays as it is.
    func use(_ k: BrandKit) {
        var e = k.extras; let now = session.settings.extras; e.box = now.box; e.share = now.share; e.below = now.below
        session.settings.style = k.style; session.settings.title = k.title; session.settings.extras = e; session.settings.captions = true; session.settings.automaticLook = false; session.settings.automaticTitle = false; saveSettings()
    }
    private var layouts: [String: CameraLayout] { (try? JSONDecoder().decode([String: CameraLayout].self, from: Data(contentsOf: layoutFile))) ?? [:] }
    var channel: String? { origin?.uploader }
    func rememberLayout() { guard let c = channel else { return }; var l = layouts; let e = session.settings.extras; l[c] = e.box.map { CameraLayout(box: $0, share: e.share, below: e.below) }; try? JSONEncoder().encode(l).write(to: layoutFile, options: .atomic) }
    func recallLayout() { guard session.settings.extras.box == nil, let c = channel, let l = layouts[c] else { return }; session.settings.extras.box = l.box; session.settings.extras.share = l.share; session.settings.extras.below = l.below }

    /// Looks for a moment the person describes and puts what it finds at the top of the list.
    func find(_ wish: String) {
        let wish = wish.trimmingCharacters(in: .whitespacesAndNewlines); guard let a = analysis, !wish.isEmpty, finding == nil else { return }
        finding = wish; found = nil
        Task {
            do {
                let new = try await pipeline.search(a, for: wish).filter { n in !clips.contains { abs($0.start - n.start) < 3 && abs($0.end - n.end) < 3 } }
                guard analysis?.project.id == a.project.id else { finding = nil; return }
                found = new.isEmpty ? "Nothing new in this video fits \u{201C}\(wish)\u{201D}." : "\(new.count) found for \u{201C}\(wish)\u{201D}, at the top of the list."
                for var c in new.reversed() { c.id += "+" + UUID().uuidString.prefix(6).lowercased(); clips.insert(c, at: 0); kept.insert(c.id); current = c.id }
                if !new.isEmpty { saveEdits() }
            } catch { found = "The search stopped: \(error.localizedDescription)" }
            finding = nil
        }
    }
}

struct FindMoment: View {
    @Environment(AppModel.self) var model
    @State private var wish = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Describe a moment to find", text: $wish).textFieldStyle(.plain).font(.pulso(14)).padding(10).background(Ink.raised, in: RoundedRectangle(cornerRadius: 9)).onSubmit { model.find(wish) }.disabled(model.finding != nil)
            if let f = model.finding { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Looking for \u{201C}\(f)\u{201D}").font(.pulso(12)).foregroundStyle(Ink.soft) } }
            else if let f = model.found { Text(f).font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

struct ExtrasPanel: View {
    @Environment(AppModel.self) var model
    let clip: Candidate
    let player: PreviewPlayer
    @State private var pointing = false
    @State private var kitName = ""
    var body: some View {
        @Bindable var m = model
        let e = model.session.settings.extras
        VStack(alignment: .leading, spacing: 10) {
            head("Your own at this moment")
            HStack { Button("Add picture or GIF") { add([.image, .gif]) { Sticker(picture: $0, at: player.time) } }.buttonStyle(QuietButton()); Button("Add sound") { add([.audio]) { Sticker(sound: $0, at: player.time) } }.buttonStyle(QuietButton()) }
            note("Added where the preview stands now. Use files you have the right to use.")
            ForEach(clip.stickers ?? []) { s in StickerRow(sticker: s, clip: clip) { n in change(s.id, n) } remove: { change(s.id, nil) } }
        }
        VStack(alignment: .leading, spacing: 10) {
            head("Player camera")
            HStack { Button(e.box == nil ? "Show where the camera is" : "Change the camera's place") { player.stop(); pointing = true }.buttonStyle(QuietButton())
                if e.box != nil { Button("Automatic") { model.session.settings.extras.box = nil; model.session.settings.extras.share = 0.36; model.session.settings.extras.below = false; model.rememberLayout() }.buttonStyle(QuietButton()) } }
            row("Camera height") { Slider(value: $m.session.settings.extras.share, in: 0.2...0.6).accessibilityLabel("Share of the picture for the camera") }
            row("Camera below") { sw($m.session.settings.extras.below, "Camera below the game") }
            note(e.box == nil ? "PULSO looks for the camera itself. Point it out when it picks the wrong place." : model.channel.map { "Remembered for \($0)." } ?? "Used for every clip of this video.")
        }
        VStack(alignment: .leading, spacing: 10) {
            head("For every clip")
            row("Zoom on reactions") { sw($m.session.settings.extras.punch, "Move in when people react") }
            row("Emoji, key words") { sw($m.session.settings.extras.emoji, "Emoji and key words in captions") }
            row("Speaker colours") { sw(Binding(get: { model.session.settings.extras.voices }, set: { model.tellApart($0) }), "A caption colour for each speaker"); if model.listening { ProgressView().controlSize(.small) } }
            if model.listening { note("Listening for who speaks when. This happens once for each video.") } else if e.voices, let t = model.analysis?.turns { note(Set(t.map(\.who)).count > 1 ? "\(Set(t.map(\.who)).count) voices found. The one who speaks most keeps the caption's own colour." : "Only one voice was found in this video.") }
            row("Logo") { file(e.logo, [.image]) { model.session.settings.extras.logo = $0 } }
            if e.logo != nil {
                row("Corner") { Picker("", selection: $m.session.settings.extras.corner) { ForEach(Extras.Corner.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden() }
                row("Logo size") { Slider(value: $m.session.settings.extras.logoSize, in: 0.06...0.4).accessibilityLabel("Logo size") }
            }
            row("Outro") { file(e.outro, [.image, .movie]) { model.session.settings.extras.outro = $0 } }
        }
        VStack(alignment: .leading, spacing: 10) {
            head("Brand kits")
            ForEach(model.kits) { k in HStack { Button(k.name) { model.use(k) }.buttonStyle(QuietButton()).help("Uses these captions, title, logo and outro"); Spacer(); Button { model.deleteKit(k) } label: { Image(systemName: "trash") }.buttonStyle(.plain).foregroundStyle(Ink.soft).accessibilityLabel("Delete the kit \(k.name)") } }
            HStack { TextField("Name for this look", text: $kitName).textFieldStyle(.plain).font(.pulso(13)).padding(7).background(Ink.raised, in: RoundedRectangle(cornerRadius: 7)); Button("Save") { model.saveKit(kitName); kitName = "" }.buttonStyle(QuietButton()).disabled(kitName.trimmingCharacters(in: .whitespaces).isEmpty) }
            note("Keeps captions, title, logo and outro together for other videos.")
        }
        .onChange(of: model.analysis?.project.id, initial: true) { model.listen() }
        .confirmationDialog("Get the voice model?", isPresented: $m.wantsVoices) { Button("Download \(Voices.size)") { model.fetchVoices() }; Button("Not now", role: .cancel) {} } message: { Text("PULSO needs a free model to tell voices apart. It is downloaded once from Hugging Face and then works on this Mac without the internet.") }
        .sheet(isPresented: $pointing) { CameraPicker(source: model.analysis?.project.source, time: player.time) }
    }
    func head(_ t: String) -> some View { Text(t).font(.pulso(14, .bold)) }
    func note(_ t: String) -> some View { Text(t).font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true) }
    func row<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View { HStack { Text(t).font(.pulso(13)).frame(width: 124, alignment: .leading); v(); Spacer(minLength: 0) } }
    func sw(_ b: Binding<Bool>, _ t: String) -> some View { Toggle(t, isOn: b).toggleStyle(.switch).controlSize(.small).labelsHidden() }
    func file(_ u: URL?, _ types: [UTType], _ set: @escaping (URL?) -> Void) -> some View { HStack { Button(u?.lastPathComponent ?? "Choose") { if let f = pick(types) { set(f) } }.buttonStyle(QuietButton()).lineLimit(1); if u != nil { Button("Remove") { set(nil) }.buttonStyle(QuietButton()) } } }
    func pick(_ t: [UTType]) -> URL? { let p = NSOpenPanel(); p.allowedContentTypes = t; return p.runModal() == .OK ? p.url : nil }
    func add(_ t: [UTType], _ f: (URL) -> Sticker) { player.stop(); if let u = pick(t) { var c = clip; c.stickers = (c.stickers ?? []) + [f(u)]; model.update(c) } }
    func change(_ id: UUID, _ n: Sticker?) { var c = clip; c.stickers = c.stickers?.compactMap { $0.id == id ? n : $0 }; if c.stickers?.isEmpty == true { c.stickers = nil }; model.update(c) }
}

private struct StickerRow: View {
    let sticker: Sticker, clip: Candidate, save: (Sticker) -> Void, remove: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Image(systemName: sticker.sound == nil ? "photo" : "speaker.wave.2").foregroundStyle(Ink.soft); Text((sticker.picture ?? sticker.sound)?.lastPathComponent ?? "").font(.pulso(13, .semibold)).lineLimit(1); Spacer(); Text("\((sticker.at - clip.start).formatted(.number.precision(.fractionLength(1)))) s").font(.pulso(12)).monospacedDigit().foregroundStyle(Ink.soft); Button(action: remove) { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(Ink.soft).accessibilityLabel("Remove") }
            line("When", \.at, clip.start...max(clip.start + 0.1, clip.end - 0.2))
            if sticker.picture != nil { line("How long", \.seconds, 0.5...8); line("Size", \.size, 0.1...1); line("Across", \.x, 0...1); line("Down", \.y, 0...1) }
        }.padding(10).background(Ink.raised.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
    }
    func line(_ t: String, _ k: WritableKeyPath<Sticker, Double>, _ r: ClosedRange<Double>) -> some View {
        HStack { Text(t).font(.pulso(12)).frame(width: 62, alignment: .leading); Slider(value: Binding(get: { min(r.upperBound, max(r.lowerBound, sticker[keyPath: k])) }, set: { var s = sticker; s[keyPath: k] = $0; save(s) }), in: r).controlSize(.small).accessibilityLabel(t) }
    }
}

/// One frame of the recording to draw a box on.
struct CameraPicker: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) var dismiss
    let source: URL?, time: Double
    @State private var image: CGImage?
    @State private var box: CGRect?
    @ViewBuilder var picture: some View {
        if let image { Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit).overlay { GeometryReader { g in board(g.size) } } }
        else { ProgressView().frame(maxWidth: .infinity, minHeight: 320) }
    }
    func board(_ z: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 2).onChanged { d in drawBox(d.startLocation, d.location, z) })
            if let b = box { Rectangle().stroke(Ink.spoken, lineWidth: 2.5).frame(width: b.width * z.width, height: b.height * z.height).offset(x: b.minX * z.width, y: b.minY * z.height).allowsHitTesting(false) }
        }
    }
    func drawBox(_ p: CGPoint, _ q: CGPoint, _ z: CGSize) {
        func share(_ v: CGFloat, _ of: CGFloat) -> CGFloat { min(1, max(0, v / of)) }
        let x0 = share(min(p.x, q.x), z.width), x1 = share(max(p.x, q.x), z.width), y0 = share(min(p.y, q.y), z.height), y1 = share(max(p.y, q.y), z.height)
        box = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Draw a box around the player").font(.pulso(22, .heavy))
            picture.frame(width: 760)
            HStack { Text("PULSO widens the box to fit its place in the clip.").font(.pulso(13)).foregroundStyle(Ink.soft); Spacer(); Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button("Use this box") { model.session.settings.extras.box = box; model.rememberLayout(); model.saveSettings(); dismiss() }.buttonStyle(MainButton()).disabled((box?.width ?? 0) < 0.04 || (box?.height ?? 0) < 0.04) }
        }.padding(24).background(Color.black).task {
            box = model.session.settings.extras.box; guard let source else { return }
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: source)); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 1520, height: 1520); image = try? await g.image(at: CMTime(seconds: time, preferredTimescale: 600)).image
        }
    }
}

/// Reloads the preview only when the picture's plan changes, and redraws for the rest.
struct ExtrasWatch: ViewModifier {
    @Environment(AppModel.self) var model
    let player: PreviewPlayer
    func body(content: Content) -> some View {
        content.onChange(of: model.session.settings.extras) { a, b in
            guard let c = model.clip, let j = model.job(c) else { return }
            var x = a, y = b; for k in [\Extras.logo, \Extras.outro] { x[keyPath: k] = nil; y[keyPath: k] = nil }
            let plan = x.trims != y.trims || x.punch != y.punch || x.box != y.box || x.share != y.share || x.below != y.below
            if plan { player.load(j) } else { player.dress(j) }
            model.saveSettings()
        }
        .onChange(of: model.clip?.stickers) { if let c = model.clip, let j = model.job(c) { player.dress(j) } }
    }
}
struct BadWords: View {
    @Environment(AppModel.self) var model
    @State private var text = ""
    var body: some View {
        TextField("Usual list", text: $text).textFieldStyle(.plain).font(.pulso(13)).padding(6).background(Ink.raised, in: RoundedRectangle(cornerRadius: 6)).help("Your own words, with commas between them. Empty uses the usual list.")
            .onAppear { text = model.session.settings.extras.badWords?.joined(separator: ", ") ?? "" }
            .onChange(of: text) { let w = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }; model.session.settings.extras.badWords = w.isEmpty ? nil : w }
    }
}
