import AVFoundation
import PulsoKit
import SwiftUI

struct ClipsView: View {
    @Environment(AppModel.self) var model
    @State private var player = PreviewPlayer()
    @State private var leaving = false
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { if model.exporting != nil || model.more { leaving = true } else { model.home() } } label: { Label("Projects", systemImage: "chevron.left") }.buttonStyle(QuietButton())
                    .confirmationDialog(model.exporting != nil ? "Your clips are still being made" : "PULSO is still looking for clips", isPresented: $leaving) {
                        Button("Stay here", role: .cancel) {}
                        Button("Stop and go to Projects", role: .destructive) { model.home() }
                    } message: { Text(model.exporting != nil ? "Going to Projects stops the clip being made and the ones waiting. Finished videos are kept." : "Going to Projects stops the search. The steps that are done are kept.") }
                Button("Find clips again") { model.findAgain() }.buttonStyle(QuietButton()).disabled(model.more).help("Looks through the video again and replaces this list. Your edits are kept for moments it finds again.")
                Text(model.analysis?.project.title ?? "").font(.pulso(17, .bold)).lineLimit(1)
                Spacer()
                ExportBar()
            }.padding(.leading, 84).padding(.trailing, 22).frame(height: 64)
            PulseStrip(player: player).frame(height: 92).padding(.horizontal, 22)
            if model.clips.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("No clip here is good enough").font(.pulso(34, .heavy))
                    ForEach(model.outcomeNotes, id: \.self) { Text($0).font(.pulso(15)).foregroundStyle(Ink.soft).frame(maxWidth: 520, alignment: .leading) }
                    Button("Try another video") { model.home() }.buttonStyle(MainButton()).padding(.top, 8)
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.leading, 84)
            } else { HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 12) { FindMoment(); ClipList() }.frame(width: 330)
                Stage(player: player)
                if let c = model.clip { Inspector(clip: c, player: player).id(c.id).frame(minWidth: 300, maxWidth: 380) }
            }.padding(22) }
        }
        .sheet(isPresented: Binding(get: { model.watching }, set: { model.watching = $0 })) { CompareView(videos: model.exported, versions: model.comparing) }
        .onChange(of: model.current, initial: true) { load(play: false) }
        .onChange(of: model.clip.map { [$0.start, $0.end] }) { load(play: false) }
        .onChange(of: model.session.settings.framing) { load(play: false); model.saveSettings() }
        .onChange(of: model.session.settings.aspect) { load(play: false); model.saveSettings() }
        .modifier(ExtrasWatch(player: player))
        .onChange(of: model.session.settings.tighten) { load(play: false); model.saveSettings() }
        .onChange(of: [model.session.settings.customWidth, model.session.settings.customHeight]) { load(play: false); model.saveSettings() }
        .onChange(of: model.session.settings.grade) { player.restyle(model.session.settings); model.saveSettings() }
        .onChange(of: model.session.settings.pulse) { player.restyle(model.session.settings); model.saveSettings() }
        .onChange(of: model.session.settings.style) { player.restyle(model.session.settings) }
        .onChange(of: model.session.settings.captions) { player.restyle(model.session.settings) }
        .onChange(of: model.session.settings.title) { player.retitle(model.clip?.title ?? "", model.session.settings); model.saveSettings() }
        .onChange(of: model.session.settings.titles) { player.retitle(model.clip?.title ?? "", model.session.settings); model.saveSettings() }
        .onChange(of: model.clip?.title) { player.retitle(model.clip?.title ?? "", model.session.settings) }
        .onChange(of: model.clip?.correction) { if let c = model.clip, let j = model.job(c) { player.reword(j) } }
        .onChange(of: [model.session.settings.extras.translate, model.clip?.translated?[model.session.settings.extras.translate ?? ""]?.from]) { if let c = model.clip, let j = model.job(c) { player.reword(j) } }
        .onChange(of: model.session.settings.extras.voices ? model.analysis?.turns?.count ?? 0 : 0) { if let c = model.clip, let j = model.job(c) { player.reword(j) } }
        .onChange(of: model.clip?.crop) { if let p = model.clip?.crop { player.place(p) } else { load(play: false) } }
        .onChange(of: model.moment) { old, _ in model.changed(from: old) }
        .onDisappear { player.stop() }
    }
    func load(play: Bool) { if let c = model.clip, let j = model.job(c) { player.load(j) } }
}

/// The whole recording as its own loudness, with every clip lit where it happened.
struct PulseStrip: View {
    @Environment(AppModel.self) var model
    let player: PreviewPlayer
    @State private var bars: [Double] = []
    var body: some View {
        GeometryReader { g in
            let total = max(1, model.analysis?.project.info.duration ?? 1)
            let shown = bars, clips = model.clips, kept = model.kept, current = model.current
            ZStack {
                Canvas { c, size in
                    let w = size.width / Double(max(1, shown.count)), mid = size.height / 2
                    for (i, b) in shown.enumerated() {
                        let t = (Double(i) + 0.5) / Double(shown.count) * total, hit = clips.first { $0.start <= t && t < $0.end }
                        let h = max(2, b * size.height), on = hit.map { kept.contains($0.id) } ?? false
                        let col: Color = hit != nil && hit?.id == current ? Ink.spoken : hit != nil ? (on ? Ink.text : Ink.soft.opacity(0.7)) : Ink.raised
                        c.fill(Path(roundedRect: CGRect(x: Double(i) * w, y: mid - h / 2, width: max(1, w - 1.5), height: h), cornerRadius: 1), with: .color(col))
                    }
                }
                TimelineView(.animation(minimumInterval: 1 / 20, paused: !player.playing)) { _ in
                    let _ = player.revision
                    Rectangle().fill(Ink.text).frame(width: 2).position(x: player.time / total * g.size.width, y: g.size.height / 2)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { p in
                let t = p.x / g.size.width * total
                if let c = model.clips.min(by: { gap($0, t) < gap($1, t) }), gap(c, t) < total * 0.02 { model.current = c.id }
            }
            .task(id: "\(Int(g.size.width))\(model.analysis?.project.id ?? "")") { bars = measure(Int(g.size.width / 4)) }
        }
        .accessibilityLabel("Recording timeline with \(model.clips.count) clips")
    }
    func gap(_ c: Candidate, _ t: Double) -> Double { t < c.start ? c.start - t : max(0, t - c.end) }
    func measure(_ n: Int) -> [Double] {
        guard let l = model.analysis?.signals.loudness, !l.isEmpty, n > 0 else { return [] }
        let raw = (0..<n).map { i -> Double in let a = i * l.count / n, b = max(a + 1, (i + 1) * l.count / n); return Double(l[a..<min(b, l.count)].max() ?? -90) }
        let s = raw.sorted(), lo = s[s.count / 20], hi = max(lo + 6, s[s.count * 99 / 100])
        return raw.map { pow(min(1, max(0, ($0 - lo) / (hi - lo))), 1.6) }
    }
}

struct ClipList: View {
    @Environment(AppModel.self) var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(model.outcomeNotes, id: \.self) { Text($0).font(.pulso(12)).foregroundStyle(Ink.soft).padding(.horizontal, 12).padding(.bottom, 8) }
                if model.more { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("\(model.clips.count) \(model.clips.count == 1 ? "clip is" : "clips are") finished. Still looking for more.").font(.pulso(12)).foregroundStyle(Ink.soft) }.padding(.horizontal, 12).padding(.bottom, 8).accessibilityElement(children: .combine) }
                HStack(spacing: 8) {
                    Text("\(model.keptClips.count) of \(model.clips.count) ticked").font(.pulso(12)).foregroundStyle(Ink.soft).monospacedDigit(); Spacer()
                    Button("Tick all") { model.tick(true) }.buttonStyle(QuietButton()).disabled(model.keptClips.count == model.clips.count)
                    Button("Tick none") { model.tick(false) }.buttonStyle(QuietButton()).disabled(model.keptClips.isEmpty)
                }.padding(.horizontal, 12).padding(.bottom, 6)
                ForEach(model.clips) { c in
                    let on = model.kept.contains(c.id)
                    HStack(spacing: 12) {
                        Toggle("Keep \(c.title)", isOn: Binding(get: { on }, set: { _ in model.toggle(c.id) })).labelsHidden().toggleStyle(.checkbox)
                        Button { model.current = c.id } label: { HStack(spacing: 12) { VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 5) { if c.favourite == true { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Ink.spoken).accessibilityLabel("Favourite") }; Text(c.title).font(.pulso(15, .semibold)).lineLimit(2) }
                            Text("\(c.kindLabel), \(clock(c.start)) to \(clock(c.end))").font(.pulso(12)).foregroundStyle(Ink.soft)
                            Text("\(c.scores.potentialLabel) engagement potential").font(.pulso(12)).foregroundStyle(Ink.soft)
                        }
                        Spacer(minLength: 4)
                        Text("\(Int(c.scores.overall.rounded()))").font(.pulso(22, .heavy)).monospacedDigit().foregroundStyle(c.id == model.current ? Ink.spoken : Ink.text)
                        }.multilineTextAlignment(.leading).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(c.id == model.current ? .isSelected : [])
                        DownloadButton(clip: c)
                    }
                    .opacity(on ? 1 : 0.5).padding(12).background(c.id == model.current ? Ink.raised : .clear, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                    .contextMenu { ClipMenu(clip: c, time: nil) }
                }
            }
        }.scrollIndicators(.never)
    }
}
extension Candidate { var kindLabel: String { story.map { $0.kind == .nothing ? category.rawValue.capitalized : $0.kind.label } ?? category.rawValue.capitalized } }
extension AppModel { var outcomeNotes: [String] { analysis?.outcome.notes ?? [] } }

struct Stage: View {
    @Environment(AppModel.self) var model
    let player: PreviewPlayer
    var body: some View {
        let s = model.session.settings.size
        VStack(spacing: 14) {
            PreviewSurface(player: player).overlay { if guide { SafeArea() } }.gesture(DragGesture(minimumDistance: 2).onChanged { move($0.translation) }.onEnded { _ in settle() }, isEnabled: moving).gesture(MagnifyGesture().onChanged { g in guard let p = model.clip?.crop else { return }; let s = pinch ?? (p.zoom ?? 1); pinch = s; zoom.wrappedValue = min(2, max(nearest, log2(s * g.magnification))) }.onEnded { _ in pinch = nil; settle() }, isEnabled: moving).overlay { if !moving, model.session.settings.captions { CaptionHandles(player: player) } }.aspectRatio(CGFloat(s.width) / CGFloat(s.height), contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay { if player.unplayable { Text("macOS cannot preview this file type. Exporting still works.").font(.pulso(14)).multilineTextAlignment(.center).padding() } }
                .overlay { GeometryReader { g in Color.clear.onChange(of: g.size, initial: true) { frame = g.size } }.allowsHitTesting(false) }
                .onTapGesture { player.toggle() }
            HStack(spacing: 14) {
                Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").frame(width: 16) }.buttonStyle(QuietButton()).keyboardShortcut(.space, modifiers: []).accessibilityLabel(player.playing ? "Pause" : "Play")
                Button { player.step(-1) } label: { Image(systemName: "backward.frame.fill") }.buttonStyle(QuietButton()).keyboardShortcut(.leftArrow, modifiers: .option).help("One frame back").accessibilityLabel("One frame back")
                Button { player.step(1) } label: { Image(systemName: "forward.frame.fill") }.buttonStyle(QuietButton()).keyboardShortcut(.rightArrow, modifiers: .option).help("One frame forward").accessibilityLabel("One frame forward")
                TimelineView(.animation(minimumInterval: 0.2, paused: !player.playing)) { _ in
                    Slider(value: Binding(get: { player.clipTime }, set: { player.seek($0) }), in: 0...max(0.1, player.length)).accessibilityLabel("Position")
                }
                Text(player.planning ? "Finding faces" : clock(player.length)).font(.pulso(12, .semibold)).foregroundStyle(Ink.soft).monospacedDigit().frame(minWidth: 40)
            }.frame(maxWidth: 420)
            if moving, model.clip?.crop != nil {
                HStack(spacing: 10) {
                    Image(systemName: "minus.magnifyingglass").foregroundStyle(Ink.soft).accessibilityHidden(true)
                    Slider(value: zoom, in: nearest...2) { editing in if !editing { settle() } }.accessibilityLabel("Zoom")
                    Image(systemName: "plus.magnifyingglass").foregroundStyle(Ink.soft).accessibilityHidden(true)
                    Text("\(Int((pow(2, zoom.wrappedValue) * 100).rounded())) %").font(.pulso(12, .semibold)).foregroundStyle(Ink.soft).monospacedDigit().frame(minWidth: 44, alignment: .trailing)
                }.frame(maxWidth: 420).help("All the way left shows the whole picture")
            }
            HStack(spacing: 8) {
                chip("Move and zoom", moving) { moving.toggle(); if moving, let c = model.clip, c.crop == nil { var n = c; let a = player.camera.at(max(0, Int((player.time - c.start) * Double(model.session.settings.fps)))); n.crop = .init(x: a.0, y: a.1); model.update(n) } }.help("Drag the picture to choose what is in view for this clip")
                if model.clip?.crop != nil { Button { moving = false; if var c = model.clip { c.crop = nil; model.update(c) } } label: { Text("Automatic").fixedSize() }.buttonStyle(QuietButton()).help("Lets PULSO follow the action again") }
                if model.session.settings.style.x != nil { Button { model.unplaceCaptions() } label: { Text("Reset subtitles").fixedSize() }.buttonStyle(QuietButton()).help("Puts the subtitles back where their look has them") }
                chip("Safe area", guide) { guide.toggle() }.help("Where the apps put their own buttons and text. An estimate from published guides.")
                if let c = model.clip { Menu { ClipMenu(clip: c, time: player.time) } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 26).accessibilityLabel("More for this clip") }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).onChange(of: model.current) { moving = false }
            .onAppear { model.playhead = { [weak player] in player?.time } }
    }
    @State private var moving = false
    @AppStorage("safeArea") private var guide = false
    @State private var frame = CGSize.zero
    @State private var from: Candidate.Placement?
    @State private var at: Candidate.Placement?
    @State private var pinch: Double?
    func chip(_ t: String, _ on: Bool, _ f: @escaping () -> Void) -> some View { Button(action: f) { Text(t).fixedSize() }.buttonStyle(QuietButton()).overlay { RoundedRectangle(cornerRadius: 8).stroke(on ? Ink.spoken : .clear, lineWidth: 1.5) }.accessibilityAddTraits(on ? .isSelected : []) }
    func move(_ d: CGSize) {
        guard let c = model.clip, let p = c.crop, let i = model.analysis?.project.info, frame.width > 1 else { return }
        let s = from ?? p; from = s
        let k = max(frame.width / Double(i.width), frame.height / Double(i.height)) * (s.zoom ?? 1), w = Double(i.width) * k, h = Double(i.height) * k
        // What is already completely in view has nowhere to go.
        let mx = min(0.5, frame.width / w / 2), my = min(0.5, frame.height / h / 2)
        let n = Candidate.Placement(x: min(1 - mx, max(mx, s.x - d.width / w)), y: min(1 - my, max(my, s.y - d.height / h)), zoom: s.zoom); at = n; player.place(n)
    }
    /// 1 fills the frame.
    var zoom: Binding<Double> { Binding(get: { log2(at?.zoom ?? model.clip?.crop?.zoom ?? 1) }, set: { v in guard let p = at ?? model.clip?.crop else { return }; let z = abs(v) < 0.04 ? 1 : pow(2, v); let n = Candidate.Placement(x: p.x, y: p.y, zoom: z == 1 ? nil : z); at = n; player.place(n) }) }
    var nearest: Double { guard let i = model.analysis?.project.info else { return -1 }; return log2(min(0.98, ClipRenderer.farthest(i, model.session.settings.size))) }
    func settle() { if var c = model.clip, let a = at { c.crop = a; model.update(c) }; from = nil; at = nil }
}

/// The part of a tall video that no app covers, taken from the published estimate PULSO keeps in its library.
struct SafeArea: View {
    var body: some View { GeometryReader { g in let k = g.size.width / 1080, y = g.size.height / 1920
        Rectangle().path(in: CGRect(x: 60 * k, y: 210 * y, width: 900 * k, height: 1340 * y)).stroke(Ink.spoken.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) }.allowsHitTesting(false) }
}

struct ClipMenu: View {
    @Environment(AppModel.self) var model
    let clip: Candidate, time: Double?
    var body: some View {
        Button("Download this clip") { model.download(clip) }
        Button(clip.favourite == true ? "Remove from favourites" : "Add to favourites") { model.favour(clip) }
        Button("Make a copy") { model.duplicate(clip) }
        if let t = time { Button("Split where the preview is") { model.split(clip, at: t) }.disabled(t - clip.start < 3 || clip.end - t < 3) }
        if let n = model.following(clip) { Button("Join with \u{201C}\(n.title)\u{201D}") { model.join(clip) } }
        if clip.id.contains("+") { Divider(); Button("Remove this copy") { model.removeCopy(clip) } }
    }
}

struct Inspector: View {
    enum Tab: String, CaseIterable { case story = "Story", words = "Words", title = "Title", look = "Look", sound = "Sound", extras = "Extras", post = "Post" }
    @Environment(AppModel.self) var model
    let clip: Candidate
    let player: PreviewPlayer
    @State private var title = ""
    @AppStorage("inspector") private var tab = Tab.story
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            TextField("Title", text: $title, axis: .vertical).textFieldStyle(.plain).font(.pulso(22, .heavy)).onSubmit(saveTitle).onChange(of: title) { saveTitle() }
                .onAppear { title = clip.title }.onChange(of: clip.title) { if title.trimmingCharacters(in: .whitespacesAndNewlines) != clip.title { title = clip.title } }
            // Seven names do not fit in a system switch at the narrowest width.
            HStack(spacing: 2) {
                ForEach(Tab.allCases, id: \.self) { t in
                    Button { tab = t } label: { Text(t.rawValue).font(.pulso(12.5, tab == t ? .bold : .medium)).lineLimit(1).fixedSize().foregroundStyle(tab == t ? Ink.text : Ink.soft).frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(tab == t ? Ink.raised : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityAddTraits(tab == t ? .isSelected : [])
                }
            }
            // The title and the tabs stay put while the rest scrolls.
            ScrollView { VStack(alignment: .leading, spacing: 20) { switch tab { case .story: story; case .post: PostPanel(clip: clip); case .words: WordsEditor(clip: clip, player: player); case .title: titling; case .look: look; case .sound: sound; case .extras: ExtrasPanel(clip: clip, player: player) } }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 20) }.scrollIndicators(.never).id(tab)
        }
    }

    @ViewBuilder var story: some View {
        VStack(alignment: .leading, spacing: 6) { heading("What happens"); body(clip.metadata.description)
            if let s = clip.story, !s.cause.isEmpty, !s.cause.lowercased().contains("not shown") { Text("What set it off: \(s.cause)").font(.pulso(13)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true) } }
        VStack(alignment: .leading, spacing: 6) {
            heading("Why PULSO chose it"); body(clip.explanation.isEmpty ? clip.reasons.joined(separator: ". ") : clip.explanation)
            if !clip.explanation.isEmpty, !clip.reasons.isEmpty { Text(clip.reasons.joined(separator: ". ") + ".").font(.pulso(13)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true) }
            ForEach(clip.concerns, id: \.self) { Label($0, systemImage: "exclamationmark.circle").font(.pulso(13)).foregroundStyle(Ink.alert).fixedSize(horizontal: false, vertical: true) }
        }
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) { heading("Context quality"); Spacer(); Text("\(Int(clip.scores.overall.rounded())) of 100").font(.pulso(15, .heavy)).monospacedDigit() }
            ForEach(clip.scores.weighting, id: \.0) { w in
                let v = clip.scores[keyPath: w.1]
                HStack { Text(w.0).font(.pulso(13)).foregroundStyle(Ink.soft).frame(width: 158, alignment: .leading)
                    GeometryReader { g in Capsule().fill(Ink.raised).overlay(alignment: .leading) { Capsule().fill(Ink.text).frame(width: g.size.width * v / 100) } }.frame(height: 4)
                    Text("\(Int(v))").font(.pulso(13, .semibold)).monospacedDigit().frame(width: 28, alignment: .trailing) }.accessibilityElement(children: .combine)
            }
            Text("Engagement potential: \(clip.scores.potentialLabel.lowercased()). Both are estimates from the words, sound and picture, not a prediction of views.").font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
        }
        VStack(alignment: .leading, spacing: 8) { heading("Cut"); trim("Starts", clip.start) { nudge($0, 0) }; trim("Ends", clip.end) { nudge(0, $0) } }
        VStack(alignment: .leading, spacing: 6) { heading("What is said"); Text(model.job(clip)?.words.map(\.text).joined(separator: " ") ?? "").font(.pulso(14)).lineSpacing(3).textSelection(.enabled) }
    }

    @ViewBuilder var titling: some View {
        @Bindable var m = model
        let on = model.session.settings.titles
        VStack(alignment: .leading, spacing: 8) {
            heading("Other titles for this clip")
            ForEach(clip.metadata.titles.dropFirst().filter { $0 != title }.prefix(10), id: \.self) { t in
                Button { title = t } label: { Text(t).font(.pulso(14)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).help("Use this title")
            }
            Button(model.writing == clip.id ? "Writing titles" : "Write more titles") { model.moreTitles(clip) }.buttonStyle(QuietButton()).disabled(model.writing != nil)
        }
        VStack(alignment: .leading, spacing: 12) {
            heading("Style for every clip")
            TitleGallery(minimum: 128)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow { label("Font"); HStack { Picker("", selection: $m.session.settings.title.font) { ForEach(model.fonts, id: \.self) { Text($0).tag($0) } }.labelsHidden(); Button("Add") { model.addFont() }.buttonStyle(QuietButton()).help("Adds a font file of your own") } }
                GridRow { label("Text colour"); swatch($m.session.settings.title.color, "Text colour") }
                GridRow { label("Behind text"); HStack { Picker("", selection: $m.session.settings.title.backing) { Text("Nothing").tag(TitleStyle.Backing.none); Text("A bar per line").tag(TitleStyle.Backing.lines); Text("One card").tag(TitleStyle.Backing.card) }.labelsHidden(); swatch($m.session.settings.title.backingColor, "Colour behind the text") } }
                GridRow { label("Outline"); HStack { Slider(value: $m.session.settings.title.outline, in: 0...24).accessibilityLabel("Outline width"); swatch($m.session.settings.title.outlineColor, "Outline colour") } }
                GridRow { label("Size"); Slider(value: $m.session.settings.title.size, in: 44...130).accessibilityLabel("Title size") }
                GridRow { label("Position"); HStack { Picker("", selection: Binding(get: { model.session.settings.title.position == nil }, set: { model.session.settings.title.position = $0 ? nil : 0.2 })) { Text("Avoid faces").tag(true); Text("Set by hand").tag(false) }.labelsHidden()
                    if let p = model.session.settings.title.position { Slider(value: Binding(get: { p }, set: { model.session.settings.title.position = $0 }), in: 0.1...0.85).accessibilityLabel("Height on screen") } } }
                GridRow { label("Time"); HStack { Slider(value: $m.session.settings.title.duration, in: 1...6, step: 0.1).accessibilityLabel("Seconds on screen"); Text("\(model.session.settings.title.duration.formatted(.number.precision(.fractionLength(1)))) s").font(.pulso(13, .semibold)).monospacedDigit() } }
                GridRow { label("Movement"); Picker("", selection: Binding(get: { model.session.settings.title.animation }, set: { model.session.settings.title.animation = $0 })) { ForEach(TitleStyle.Animation.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) } }.labelsHidden() }
                GridRow { label("Capitals"); Toggle("All capitals", isOn: $m.session.settings.title.uppercase).labelsHidden() }
            }.disabled(!on).opacity(on ? 1 : 0.45).onChange(of: model.session.settings.title) { a, b in if a.name == b.name { model.session.settings.automaticTitle = false } }
        }
    }
    static let fonts: [String] = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }
    func swatch(_ b: Binding<RGBA>, _ name: String) -> some View {
        ColorPicker(name, selection: Binding(get: { Color(.sRGB, red: b.wrappedValue.r, green: b.wrappedValue.g, blue: b.wrappedValue.b, opacity: b.wrappedValue.a) }, set: { c in
            if let n = NSColor(c).usingColorSpace(.sRGB) { b.wrappedValue = RGBA(red: n.redComponent, green: n.greenComponent, blue: n.blueComponent, alpha: n.alphaComponent) } })).labelsHidden()
    }
    func label(_ t: String) -> some View { Text(t).font(.pulso(13)).gridColumnAlignment(.leading) }
    func body(_ t: String) -> some View { Text(t).font(.pulso(14)).lineSpacing(2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }

    @ViewBuilder var look: some View {
        @Bindable var m = model
        VStack(alignment: .leading, spacing: 10) { heading("Subtitles for every clip"); CaptionDetails(clip: clip) }
        VStack(alignment: .leading, spacing: 10) { heading("Ready-made subtitle looks"); CaptionGallery(minimum: 128) }
        VStack(alignment: .leading, spacing: 10) {
            heading("A different edit")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 8)], spacing: 8) {
                versionButton("My own", "The settings you chose yourself", nil)
                ForEach(Variation.all) { versionButton($0.name, $0.about, $0) }
            }
            Button("Export this clip in all four") { model.exportVersions(clip) }.buttonStyle(QuietButton()).disabled(model.exporting != nil)
        }
        PaceControls()
        VStack(alignment: .leading, spacing: 8) {
            heading("Picture for every clip")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow { label("Framing"); Picker("", selection: $m.session.settings.framing) {
                    Text("Automatic").tag(FramingMode.speaker); Text("Player camera over game").tag(FramingMode.gameplay); Text("Follow the largest face").tag(FramingMode.face); Text("Center").tag(FramingMode.center); Text("Whole picture, blurred edges").tag(FramingMode.blur); Text("Whole picture, black edges").tag(FramingMode.original)
                }.labelsHidden() }
                GridRow { label("Shape"); Picker("", selection: $m.session.settings.aspect) { ForEach(AspectRatio.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden() }
                GridRow { label("Own size"); HStack(spacing: 6) {
                    Toggle("Own size", isOn: Binding(get: { model.session.settings.customWidth != nil }, set: { on in let z = model.session.settings.aspect.size; model.session.settings.customWidth = on ? z.width : nil; model.session.settings.customHeight = on ? z.height : nil })).toggleStyle(.switch).controlSize(.small).labelsHidden()
                    if model.session.settings.customWidth != nil { number("Width", $m.session.settings.customWidth); Text("by").font(.pulso(12)).foregroundStyle(Ink.soft); number("Height", $m.session.settings.customHeight) }
                } }
                GridRow { label("Colour"); VStack(alignment: .leading, spacing: 8) { Picker("", selection: $m.session.settings.grade) { ForEach(Grade.presets + (Grade.presets.contains(model.session.settings.grade) ? [] : [model.session.settings.grade]), id: \.self) { Text($0.name).tag($0) } }.labelsHidden(); GradeSliders() } }
                GridRow { label("Step closer"); Slider(value: $m.session.settings.pulse, in: 0...1).accessibilityLabel("Step closer between sentences").help("The view moves a little closer and back from one sentence to the next") }
                GridRow { label("Frames"); Picker("", selection: $m.session.settings.fps) { ForEach(Array(Set([24, 25, 30, 50, 60, model.session.settings.fps])).sorted(), id: \.self) { Text("\($0) per second").tag($0) } }.labelsHidden() }
                GridRow { label("Quality"); Picker("", selection: $m.session.settings.bitrate) { ForEach(Array(Set([6_000_000, 10_000_000, 16_000_000, 24_000_000, model.session.settings.bitrate])).sorted(), id: \.self) { Text(Self.quality($0)).tag($0) } }.labelsHidden() }
                GridRow { label("Sharper"); Toggle("Get each clip again in the largest picture the site has", isOn: $m.session.settings.fine).toggleStyle(.switch).controlSize(.small).labelsHidden().help("For videos from a link. When a clip is downloaded, PULSO gets only its seconds in up to 4K, so cropping stays sharp. It needs the internet and takes a little longer.") }
                GridRow { label("Short pauses"); Toggle("Cut short pauses, um and words said twice", isOn: $m.session.settings.extras.trims).toggleStyle(.switch).controlSize(.small).labelsHidden().help("Cuts short pauses, um and words said twice. Laughter and results stay.") }
                GridRow { label("Tighten"); Toggle("Shorten long stretches without speech", isOn: $m.session.settings.tighten).toggleStyle(.switch).controlSize(.small).labelsHidden() }
            }
        }
        if model.session.settings.tighten || model.session.settings.extras.trims, let j = model.job(clip) {
            body(j.skips.isEmpty ? "This clip has nothing to shorten, so it stays as it is." : "This clip goes from \(Int((j.end - j.start).rounded())) to \(Int(j.duration.rounded())) seconds. Quiet stretches become short jumps. Results and reactions stay.").foregroundStyle(Ink.soft)
        }
        if let e = Playbook.entry(model.analysis?.outcome.focus, model.analysis?.outcome.genre?.kind) {
            VStack(alignment: .leading, spacing: 6) {
                heading("What others advise: \(e.name.lowercased())")
                body("Length: \(e.seconds.lowerBound) to \(e.seconds.upperBound) seconds.\nOpen with: \(e.opening.prefix(1).lowercased() + e.opening.dropFirst()).\nEnd: \(e.ending.prefix(1).lowercased() + e.ending.dropFirst()).\nAvoid: \(e.avoid.prefix(1).lowercased() + e.avoid.dropFirst()).")
                Text("Evidence. \(e.strength.rawValue). Read on \(Playbook.checked).").font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
                ForEach(e.sources, id: \.self) { s in if let u = URL(string: s) { Link(u.host() ?? s, destination: u).font(.pulso(12)) } }
            }
        }
    }
    static func quality(_ b: Int) -> String { let mb = " (\(b / 1_000_000) Mbit/s)"; return (b <= 6_000_000 ? "Small file" : b <= 10_000_000 ? "Good" : b <= 16_000_000 ? "High" : "Highest") + mb }
    @ViewBuilder var sound: some View {
        @Bindable var m = model
        VStack(alignment: .leading, spacing: 10) {
            heading("Sound for every clip")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow { label("Recording"); Slider(value: $m.session.settings.voiceLevel, in: 0...1.5).accessibilityLabel("Volume of the recording") }
                GridRow { label("Less noise"); Slider(value: $m.session.settings.extras.clean, in: 0...1).accessibilityLabel("Noise reduction").help("Lowers hiss, hum and fans behind the voice") }
                GridRow { label("Swear words"); Picker("", selection: $m.session.settings.extras.bleep) { Text("Leave them").tag(Extras.Bleep.off); Text("Bleep").tag(Extras.Bleep.tone); Text("Silence").tag(Extras.Bleep.mute) }.labelsHidden().help("Also hides them in captions and titles") }
                if model.session.settings.extras.bleep != .off { GridRow { label("Which words"); BadWords() } }
                GridRow { label("Music"); Picker("", selection: Binding(get: { model.session.settings.musicFile != nil ? "file" : model.session.settings.music?.rawValue ?? "" }, set: { v in
                    if v == "file" { let p = NSOpenPanel(); p.allowedContentTypes = [.audio]; if p.runModal() == .OK { model.session.settings.musicFile = p.url; model.session.settings.music = nil } } else { model.session.settings.musicFile = nil; model.session.settings.music = MusicMood(rawValue: v) }
                })) { Text("None").tag(""); ForEach(MusicMood.allCases, id: \.rawValue) { Text($0.rawValue.capitalized).tag($0.rawValue) }; Divider(); Text(model.session.settings.musicFile?.lastPathComponent ?? "Your own file").tag("file") }.labelsHidden() }
                GridRow { label("Music volume"); Slider(value: $m.session.settings.musicLevel, in: 0...1).accessibilityLabel("Music volume").disabled(model.session.settings.music == nil && model.session.settings.musicFile == nil) }
                GridRow { label("Effects"); Toggle("Sound effects", isOn: $m.session.settings.effects).toggleStyle(.switch).controlSize(.small).labelsHidden() }
                GridRow { label("Effect volume"); Slider(value: $m.session.settings.effectsLevel, in: 0...1).accessibilityLabel("Effect volume").disabled(!model.session.settings.effects) }
            }
            Text("PULSO writes the music itself, so it needs no licence. It steps back while someone speaks. The preview plays the recording only. Music, effects, bleeps and noise reduction are added when you export.").font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
        }.onChange(of: model.session.settings) { model.saveSettings() }
    }
    func versionButton(_ name: String, _ about: String, _ v: Variation?) -> some View {
        let on = model.version == v?.name
        return Button { model.use(v) } label: { Text(name).font(.pulso(13, on ? .bold : .medium)).frame(maxWidth: .infinity).padding(.vertical, 9).background(Ink.raised, in: RoundedRectangle(cornerRadius: 8)).overlay { RoundedRectangle(cornerRadius: 8).stroke(on ? Ink.spoken : .clear, lineWidth: 2) } }.buttonStyle(.plain).help(about).accessibilityAddTraits(on ? .isSelected : [])
    }
    func number(_ n: String, _ v: Binding<Int?>) -> some View { TextField(n, value: v, format: .number.grouping(.never)).textFieldStyle(.plain).font(.pulso(13)).padding(6).frame(width: 58).background(Ink.raised, in: RoundedRectangle(cornerRadius: 6)).accessibilityLabel(n) }
    func heading(_ t: String) -> some View { Text(t).font(.pulso(14, .bold)) }
    func trim(_ t: String, _ v: Double, _ f: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(t).font(.pulso(13)).frame(width: 48, alignment: .leading); Text(clock(v) + String(format: ".%d", Int(v * 10) % 10)).font(.pulso(13, .semibold)).monospacedDigit().frame(width: 62, alignment: .leading)
            ForEach([-5.0, -0.5, 0.5, 5], id: \.self) { d in Button(d > 0 ? "+\(d.formatted())" : d.formatted()) { f(d) }.buttonStyle(QuietButton()).accessibilityLabel("\(t) \(abs(d).formatted()) seconds \(d > 0 ? "later" : "earlier")") }
        }
    }
    func nudge(_ a: Double, _ b: Double) {
        var c = clip; let total = model.analysis?.project.info.duration ?? c.end
        let s = min(max(0, c.start + a), c.end - 3), e = max(min(total, c.end + b), s + 3)
        guard e - s <= 180 else { return }
        c.start = s; c.end = e; model.update(c)
    }
    func saveTitle() {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty, t != clip.title else { return }
        var c = clip; c.metadata.titles.removeAll { $0 == t }; if let old = clip.metadata.titles.first, title.hasPrefix(old) || old.hasPrefix(title) { c.metadata.titles.removeFirst() }
        c.metadata.titles.insert(t, at: 0); model.update(c)
    }
}

struct ExportBar: View {
    @Environment(AppModel.self) var model
    var body: some View {
        if let e = model.exporting {
            VStack(alignment: .trailing, spacing: 5) { Text(e.detail).font(.pulso(12)).foregroundStyle(Ink.soft).lineLimit(1); ProgressView(value: e.fraction).frame(width: 260) }
            Button("Stop") { model.cancel() }.buttonStyle(QuietButton())
        } else {
            if let p = model.problem { Text(p).font(.pulso(13)).foregroundStyle(Ink.alert).lineLimit(2) }
            if let u = model.montage { Button("Show montage") { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(QuietButton()) }
            if let f = model.exportFolder {
                let bad = model.exported.filter { !$0.quality.passed }
                Text(bad.isEmpty ? "Exported \(model.exported.count). All checks passed" : "Exported \(model.exported.count). Look at: \(bad.map(\.candidate.title).joined(separator: ", "))").font(.pulso(13)).foregroundStyle(bad.isEmpty ? Ink.soft : Ink.alert).lineLimit(1)
                    .help(bad.flatMap { b in b.quality.checks.filter { !$0.passed }.map { "\(b.candidate.title): \($0.name), \($0.detail)" } }.joined(separator: "\n"))
                if !model.exported.isEmpty { Button(model.comparing ? "Compare" : "Watch") { model.watching = true }.buttonStyle(QuietButton()) }
                Button(model.zipping ? "Making the ZIP" : "Make a ZIP") { model.zip() }.buttonStyle(QuietButton()).disabled(model.zipping).help("Videos, captions, pictures and texts in one file")
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(model.exported.isEmpty ? [f] : model.exported.map(\.video)) }.buttonStyle(QuietButton())
            }
            let n = model.keptClips.count
            MoreExports()
            Button(n == 1 ? "Export 1 clip" : "Export \(n) clips") { model.export() }.buttonStyle(MainButton()).disabled(n == 0).keyboardShortcut("e")
        }
    }
}
