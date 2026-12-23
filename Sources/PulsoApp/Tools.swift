import PulsoKit
import SwiftUI
import Translation

/// The finer points of the captions, under the gallery.
struct CaptionDetails: View {
    @Environment(AppModel.self) var model
    let clip: Candidate
    @State private var wanted: TranslationSession.Configuration?
    var body: some View {
        @Bindable var m = model
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow { label("Font"); HStack { Picker("", selection: $m.session.settings.style.font) { ForEach(model.fonts, id: \.self) { Text($0).tag($0) } }.labelsHidden(); Button("Add") { model.addFont() }.buttonStyle(QuietButton()).help("Adds a font file of your own") } }
            GridRow { label("Size"); Slider(value: $m.session.settings.style.size, in: 20...240).accessibilityLabel("Caption size") }
            GridRow { label("Height"); Slider(value: $m.session.settings.style.position, in: 0.05...0.95).accessibilityLabel("Caption height on screen, left is higher") }
            GridRow { label("Place"); HStack(spacing: 6) { ForEach([("Top", 0.16), ("Middle", 0.5), ("Bottom", 0.78)], id: \.0) { n, y in Button(n) { model.placeCaptions(0.5, y) }.buttonStyle(QuietButton()) } } }
            GridRow { Text(""); Text("Or drag the subtitles on the picture. A corner makes them bigger or smaller, a side makes them wider or narrower.").font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true) }
            GridRow { label("Side"); Picker("Side", selection: $m.session.settings.style.alignment) { Image(systemName: "text.alignleft").accessibilityLabel("Left").tag(CaptionStyle.Alignment.left); Image(systemName: "text.aligncenter").accessibilityLabel("Centre").tag(CaptionStyle.Alignment.center); Image(systemName: "text.alignright").accessibilityLabel("Right").tag(CaptionStyle.Alignment.right) }.pickerStyle(.segmented).labelsHidden().frame(width: 120) }
            GridRow { label("Language"); HStack {
                Picker("Language", selection: Binding(get: { model.session.settings.extras.translate ?? "" }, set: { model.speak($0.isEmpty ? nil : $0) })) { Text("As spoken").tag(""); Divider(); ForEach(model.languages, id: \.self) { Text(CaptionTranslator.name($0)).tag($0) } }.labelsHidden()
                if model.translating { ProgressView().controlSize(.small) } } }
        }
        .disabled(!model.session.settings.captions).opacity(model.session.settings.captions ? 1 : 0.45)
        .onChange(of: model.session.settings.style) { a, b in if a.name == b.name { model.session.settings.automaticLook = false; model.saveSettings() } }
        .task(id: model.analysis?.project.id) { model.listLanguages() }
        .task(id: clip.id) { model.translate() }
        .onChange(of: model.fetching) { if let l = model.fetching, let from = model.analysis?.transcript.locale { wanted = .init(source: .init(identifier: from), target: .init(identifier: l)) } }
        .translationTask(wanted) { s in
            let l = model.fetching
            do { try await s.prepareTranslation(); model.fetching = nil; wanted = nil; if let l { model.speak(l) } } catch { model.fetching = nil; wanted = nil } // the person said no, so nothing changes
        }
        CaptionFinish()
        if model.session.settings.extras.translate != nil { Text("Translated on this Mac by Apple's translator. Read it once before you post, because names and jokes are easily missed.").font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true) }
    }
    func label(_ t: String) -> some View { Text(t).font(.pulso(13)).gridColumnAlignment(.leading) }
}

/// Every other part of how the subtitles are drawn. The preview and the exported video use the same drawing.
struct CaptionFinish: View {
    @Environment(AppModel.self) var model
    @AppStorage("captionFinish") private var open = false
    var body: some View {
        @Bindable var m = model
        DisclosureGroup(isExpanded: $open) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow { label("Letters"); HStack(spacing: 12) { colour("Letter colour", $m.session.settings.style.color); Toggle("Capitals", isOn: $m.session.settings.style.uppercase).toggleStyle(.checkbox).font(.pulso(13)) } }
                GridRow { label("Spoken word"); HStack(spacing: 12) { colour("Colour of the word being said", $m.session.settings.style.highlightColor)
                    Picker("How it stands out", selection: $m.session.settings.style.highlight) { ForEach([(CaptionStyle.Highlight.none, "Like the rest"), (.color, "Colour"), (.karaoke, "Fills up"), (.box, "Box"), (.scale, "Grows"), (.reveal, "Appears")], id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden() } }
                line("Thickness", $m.session.settings.style.weight, -0.4...0.62)
                line("Line spacing", $m.session.settings.style.lineSpacing, 0.95...1.7)
                line("Letter spacing", $m.session.settings.style.letterSpacing, -2...12)
                GridRow { label("Band"); HStack { if model.session.settings.style.background != nil { colour("Band colour", band) }; Slider(value: strength, in: 0...1).accessibilityLabel("How solid the band behind the subtitles is") } }
                GridRow { label("Outline"); HStack { colour("Outline colour", $m.session.settings.style.outlineColor); Slider(value: $m.session.settings.style.outline, in: 0...24).accessibilityLabel("Outline width") } }
                GridRow { label("Shadow"); HStack { colour("Shadow colour", $m.session.settings.style.shadowColor); Slider(value: $m.session.settings.style.shadow, in: 0...40).accessibilityLabel("Shadow size") } }
                GridRow { label("Width"); Slider(value: Binding(get: { model.session.settings.style.width ?? 0.88 }, set: { var c = model.session.settings.style; if c.x == nil { c.x = 0.5 }; c.width = $0; model.session.settings.style = c }), in: 0.15...0.97).accessibilityLabel("Widest the subtitles may be") }
                GridRow { label("Exact place"); HStack(spacing: 6) { number("Across", Binding(get: { (model.session.settings.style.x ?? 0.5) * 100 }, set: { model.session.settings.style.x = min(1, max(0, $0 / 100)) })); number("Down", Binding(get: { model.session.settings.style.position * 100 }, set: { var c = model.session.settings.style; if c.x == nil { c.x = 0.5 }; c.position = min(1, max(0, $0 / 100)); model.session.settings.style = c })) } }
            }.padding(.top, 8)
        } label: { Text("Colours, band, outline and more").font(.pulso(12, .semibold)).foregroundStyle(Ink.soft) }
        .disabled(!model.session.settings.captions).opacity(model.session.settings.captions ? 1 : 0.45)
    }
    /// Nothing at the far left, so there is no separate switch for it.
    private var strength: Binding<Double> { Binding(get: { model.session.settings.style.background?.a ?? 0 }, set: { v in
        var c = model.session.settings.style; if v < 0.03 { c.background = nil } else { var b = c.background ?? RGBA(0x0E1116); b.a = v; c.background = b }; model.session.settings.style = c }) }
    private var band: Binding<RGBA> { Binding(get: { model.session.settings.style.background ?? RGBA(0x0E1116) }, set: { model.session.settings.style.background = $0 }) }
    private func label(_ t: String) -> some View { Text(t).font(.pulso(13)).gridColumnAlignment(.leading) }
    private func line(_ t: String, _ b: Binding<Double>, _ r: ClosedRange<Double>) -> some View { GridRow { label(t); Slider(value: b, in: r).accessibilityLabel(t) } }
    private func number(_ t: String, _ b: Binding<Double>) -> some View { HStack(spacing: 4) { Text(t).font(.pulso(12)).foregroundStyle(Ink.soft); TextField(t, value: b, format: .number.precision(.fractionLength(0...1))).textFieldStyle(.roundedBorder).labelsHidden().frame(width: 52); Text("%").font(.pulso(12)).foregroundStyle(Ink.soft) } }
    private func colour(_ t: String, _ b: Binding<RGBA>) -> some View {
        ColorPicker(t, selection: Binding(get: { Color(.sRGB, red: b.wrappedValue.r, green: b.wrappedValue.g, blue: b.wrappedValue.b, opacity: 1) }, set: { c in
            if let n = NSColor(c).usingColorSpace(.sRGB) { b.wrappedValue = RGBA(red: n.redComponent, green: n.greenComponent, blue: n.blueComponent, alpha: b.wrappedValue.a) }
        }), supportsOpacity: false).labelsHidden().help(t).accessibilityLabel(t)
    }
}

/// A colour of the person's own. Moving any of these leaves the ready-made looks behind.
struct GradeSliders: View {
    @Environment(AppModel.self) var model
    @State private var open = false
    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            VStack(spacing: 6) {
                line("Light", \.brightness, -0.25...0.25); line("Contrast", \.contrast, 0.7...1.5); line("Colour", \.saturation, 0...1.8)
                line("Warmth", \.warmth, -1...1); line("Dark edges", \.vignette, 0...1); line("Grain", \.grain, 0...1); line("Faded", \.fade, 0...0.25)
            }.padding(.top, 6)
        } label: { Text("Set by hand").font(.pulso(12, .semibold)).foregroundStyle(Ink.soft) }
    }
    func line(_ t: String, _ k: WritableKeyPath<Grade, Double>, _ r: ClosedRange<Double>) -> some View {
        HStack { Text(t).font(.pulso(12)).frame(width: 70, alignment: .leading); Slider(value: Binding(get: { model.session.settings.grade[keyPath: k] }, set: { var g = model.session.settings.grade; g[keyPath: k] = $0; g.name = "My own"; model.session.settings.grade = g }), in: r).controlSize(.small).accessibilityLabel(t) }
    }
}

/// Everything to export that is not a clip.
struct MoreExports: View {
    @Environment(AppModel.self) var model
    @State private var plan = Montage()
    var body: some View {
        @Bindable var m = model
        Menu {
            Button("Make a montage\u{2026}") { model.planning = true }.disabled(model.keptClips.count < 2)
            Divider()
            ForEach(EditorFile.Kind.allCases, id: \.self) { k in Button("Timeline for \(k.rawValue)\u{2026}") { model.editorFile(k) }.disabled(model.keptClips.isEmpty) }
        } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 28).accessibilityLabel("Other exports").help("Montage, or a timeline for another editor")
        .sheet(isPresented: $m.planning) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Montage of \(model.keptClips.count) clips").font(.pulso(22, .heavy))
                Text("Takes the strongest seconds of each ticked clip and joins them.").font(.pulso(13)).foregroundStyle(Ink.soft)
                TextField("Title over the opening (optional)", text: $plan.title).textFieldStyle(.plain).font(.pulso(15)).padding(10).background(Ink.raised, in: RoundedRectangle(cornerRadius: 9)).disabled(plan.order == .countdown)
                Picker("Order", selection: $plan.order) { ForEach(Montage.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                HStack { Text("Each moment").font(.pulso(13)); Slider(value: $plan.each, in: 4...20, step: 1).accessibilityLabel("Seconds for each moment"); Text("\(Int(plan.each)) s").font(.pulso(13, .semibold)).monospacedDigit() }
                Text("About \(clock(plan.each * Double(model.keptClips.count))) long.\(plan.order == .countdown ? " Every moment shows its number and title." : "")").font(.pulso(13)).foregroundStyle(Ink.soft)
                HStack { Spacer(); Button("Cancel") { model.planning = false }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction); Button("Make the montage") { model.planning = false; model.montage(plan) }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction) }
            }.padding(26).frame(width: 460).background(Ink.room).foregroundStyle(Ink.text)
        }
    }
}
