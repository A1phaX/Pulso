import PulsoKit
import SwiftUI

/// The ground every sample sits on: a dim room with a light in it, so white, dark and glowing text are all judged fairly.
private struct SampleGround: View {
    var body: some View { ZStack { Color(red: 0.20, green: 0.22, blue: 0.25); RadialGradient(colors: [Color(red: 0.50, green: 0.47, blue: 0.44), .clear], center: UnitPoint(x: 0.72, y: 0.3), startRadius: 0, endRadius: 130) } }
}

/// Styles drawn by the renderers that make the finished clips, so a sample can never look different from the result.
@MainActor enum Samples {
    static let words: [Word] = {
        let text = ["Small", "choices", "change", "the", "whole", "story"]
        return text.enumerated().map { i, w in let from = Double(i) * 0.5; return Word(w, from, from + 0.48) }
    }()
    static let length = 3.0, rest = 0.85
    private static var makers: [CaptionStyle: CaptionRenderer] = [:], stills: [CaptionStyle: CGImage] = [:], titles: [TitleStyle: CGImage] = [:]
    /// A strip of the frame at the captions' height, as wide as the clip, so sizes compare truthfully.
    static func caption(_ s: CaptionStyle, at t: Double? = nil) -> CGImage? {
        if t == nil, let i = stills[s] { return i }
        let r = makers[s] ?? CaptionRenderer(words: words, style: s, canvas: CGSize(width: 540, height: 960)); makers[s] = r
        let at = t ?? rest; guard let b = r.blockIndex(at: at), let whole = r.image(at: at) else { return nil }
        let h = 232.0, y = min(960 - h, max(0, 960 - r.bounds(b).midY - h / 2)), i = whole.cropping(to: CGRect(x: 0, y: y, width: 540, height: h))
        if t == nil { stills[s] = i }; return i
    }
    static func title(_ s: TitleStyle) -> CGImage? {
        if let i = titles[s] { return i }
        let i = TitleRenderer("Why We Quit Too Early", style: s, canvas: CGSize(width: 1080, height: 1920)).image; titles[s] = i; return i
    }
}

struct CaptionSample: View {
    let style: CaptionStyle; var playing = false
    @State private var began = Date()
    var body: some View {
        SampleGround().overlay {
            if playing { TimelineView(.animation(minimumInterval: 1 / 30)) { c in picture(Samples.caption(style, at: c.date.timeIntervalSince(began).truncatingRemainder(dividingBy: Samples.length))) } }
            else { picture(Samples.caption(style)) }
        }.aspectRatio(540 / 232, contentMode: .fit).clipped().onChange(of: playing) { began = Date() }
    }
    @ViewBuilder func picture(_ i: CGImage?) -> some View { if let i { Image(decorative: i, scale: 1).resizable().scaledToFill() } }
}
struct TitleSample: View {
    let style: TitleStyle
    var body: some View {
        SampleGround().overlay { GeometryReader { g in
            if let i = Samples.title(style) { let k = min(g.size.width / 1080, g.size.height * 0.86 / CGFloat(i.height)); Image(decorative: i, scale: 1).resizable().frame(width: CGFloat(i.width) * k, height: CGFloat(i.height) * k).position(x: g.size.width / 2, y: g.size.height / 2) }
        } }.aspectRatio(540 / 232, contentMode: .fit).clipped()
    }
}

/// One choice: the sample, its name under it, and a ring when chosen.
struct StyleTile<S: View>: View {
    let name: String, chosen: Bool, action: () -> Void
    @ViewBuilder let sample: (Bool) -> S
    @State private var over = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                sample(over && !still).clipShape(RoundedRectangle(cornerRadius: 7)).overlay { RoundedRectangle(cornerRadius: 7).stroke(chosen ? Ink.spoken : over ? Ink.soft : .clear, lineWidth: chosen ? 2.5 : 1) }
                Text(name).font(.pulso(12, chosen ? .bold : .medium)).foregroundStyle(chosen ? Ink.text : Ink.soft).lineLimit(1)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }.accessibilityLabel("\(name) style").accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
private struct NoSample: View {
    let text: String
    var body: some View { Ink.raised.overlay { Text(text).font(.pulso(12, .semibold)).foregroundStyle(Ink.soft).multilineTextAlignment(.center).padding(6) }.aspectRatio(540 / 232, contentMode: .fit) }
}

struct CaptionGallery: View {
    @Environment(AppModel.self) var model
    var minimum: CGFloat = 150
    var body: some View {
        let s = model.session.settings
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 12)], spacing: 12) {
            StyleTile(name: "Match the video", chosen: s.captions && s.automaticLook, action: { model.pickCaptions(automatic: true) }) { _ in NoSample(text: "Quiet for talk\nBold for games") }
            ForEach(CaptionStyle.presets, id: \.name) { p in StyleTile(name: p.name, chosen: s.captions && !s.automaticLook && s.style.name == p.name, action: { model.pickCaptions(p) }) { CaptionSample(style: p, playing: $0) } }
            StyleTile(name: "No captions", chosen: !s.captions, action: { model.pickCaptions(nil) }) { _ in NoSample(text: "None") }
        }
    }
}
struct TitleGallery: View {
    @Environment(AppModel.self) var model
    var minimum: CGFloat = 150
    var body: some View {
        let s = model.session.settings
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 12)], spacing: 12) {
            StyleTile(name: "Match the video", chosen: s.titles && s.automaticTitle, action: { model.pickTitle(automatic: true) }) { _ in NoSample(text: "Chosen from\nwhat it is") }
            ForEach(TitleStyle.presets, id: \.name) { p in StyleTile(name: p.name, chosen: s.titles && !s.automaticTitle && s.title.name == p.name, action: { model.pickTitle(p) }) { _ in TitleSample(style: p) } }
            StyleTile(name: "No title", chosen: !s.titles, action: { model.pickTitle(nil) }) { _ in NoSample(text: "None") }
        }
    }
}

/// On the first screen: the current choice shown as it will look, opening onto all of them.
struct StyleButton: View {
    enum Kind { case captions, title }
    @Environment(AppModel.self) var model
    let kind: Kind
    @State private var open = false
    var body: some View {
        let s = model.session.settings, on = kind == .captions ? s.captions : s.titles, auto = kind == .captions ? s.automaticLook : s.automaticTitle
        let name = !on ? "None" : auto ? "Match the video" : kind == .captions ? s.style.name : s.title.name
        Button { open = true } label: {
            HStack(spacing: 8) {
                if on, !auto { Group { if kind == .captions { CaptionSample(style: s.style) } else { TitleSample(style: s.title) } }.frame(height: 26).clipShape(RoundedRectangle(cornerRadius: 4)) }
                Text(name).font(.pulso(13, .semibold)); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Ink.soft)
            }
        }.buttonStyle(QuietButton()).accessibilityLabel(kind == .captions ? "Caption style, \(name)" : "Opening title style, \(name)")
        // One click picks and closes.
        .onChange(of: name) { open = false }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            ScrollView { Group { if kind == .captions { CaptionGallery(minimum: 170) } else { TitleGallery(minimum: 170) } }.padding(18) }
                .frame(width: 600, height: 470).background(Ink.panel).environment(model).foregroundStyle(Ink.text).preferredColorScheme(.dark)
        }
    }
}
