import PulsoKit
import SwiftUI

/// A style the person puts together: background, colours, lettering, movement, pace and music. Kept between starts.
@MainActor @Observable final class OwnStyle {
    static let name = "Your own"
    var style: CreativeStyle { didSet { if style != oldValue { keep() } } }
    var sample: CGImage?
    init() {
        if let d = UserDefaults.standard.data(forKey: "ownStyle"), let s = try? JSONDecoder().decode(CreativeStyle.self, from: d), !s.scenes.isEmpty, !s.palettes.isEmpty { style = s }
        else { style = .all[0]; start(from: .all[0]) }
    }
    private func keep() { UserDefaults.standard.set(try? JSONEncoder().encode(style), forKey: "ownStyle") }
    /// Takes another style over whole, as a place to begin.
    func start(from s: CreativeStyle) {
        var n = s; n.name = Self.name; n.about = "Put together by you"
        n.scenes = [s.scenes[0]]; n.palettes = [s.palettes[0]]; style = n
    }
}

struct OwnStyleView: View {
    @Bindable var own: OwnStyle
    let shape: CGFloat
    let chosen: Bool
    let use: () -> Void
    let close: () -> Void
    private static let scenes: [(Backdrop.Scene, String)] = [(.hills, "Hills"), (.sea, "Sea"), (.night, "Night sky"), (.mist, "Mist"), (.bokeh, "Soft lights"), (.paper, "Paper"), (.pattern, "Geometric pattern"), (.shapes, "Flat shapes"), (.plain, "One colour")]
    private static let motions: [(Motion, String)] = [(.still, "Still"), (.pushIn, "Slowly closer"), (.pullOut, "Slowly away"), (.panLeft, "To the left"), (.panRight, "To the right"), (.rise, "Upwards"), (.drift, "Drifting")]
    private static let changes: [(PulsoKit.Transition, String)] = [(.cut, "Cut"), (.dissolve, "Fade into each other"), (.dip, "Through black"), (.slide, "Slide"), (.zoom, "Zoom")]
    private static let arrivals: [(TextLook.Animation, String)] = [(.none, "At once"), (.fade, "Fade in"), (.lines, "Line by line"), (.words, "Word by word"), (.rise, "Rise"), (.type, "Typed"), (.grow, "Grow")]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .firstTextBaseline) { Text("Your own style").font(.pulso(24, .heavy)); Spacer(); Button("Back to styles", action: close).buttonStyle(QuietButton()) }
                HStack(alignment: .top, spacing: 32) {
                    Ink.raised.aspectRatio(shape, contentMode: .fit).overlay { if let i = own.sample { Image(decorative: i, scale: 1).resizable().scaledToFill() } }
                        .clipShape(RoundedRectangle(cornerRadius: 12)).frame(maxWidth: 260, maxHeight: 460, alignment: .top)
                    controls
                }
                Button(chosen ? "In use" : "Use this style", action: use).buttonStyle(MainButton()).disabled(chosen)
            }.padding(32).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private var controls: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
            row("Start from") { Menu("Choose a style") { ForEach(CreateModel.styles, id: \.name) { s in Button(s.name) { own.start(from: s) } } }.fixedSize() }
            row("Background") { pick("Background", Self.scenes, $own.style.scenes[0]) }
            row("Colours") {
                HStack(spacing: 8) {
                    colour("Top", $own.style.palettes[0].top); colour("Bottom", $own.style.palettes[0].bottom)
                    colour("Light", $own.style.palettes[0].glow); colour("Foreground", $own.style.palettes[0].near)
                }
            }
            row("Picture look") { Picker("Picture look", selection: $own.style.grade) { if !Grade.presets.contains(own.style.grade) { Text("From the style").tag(own.style.grade) }; ForEach(Grade.presets, id: \.name) { Text($0.name).tag($0) } }.labelsHidden().fixedSize() }
            row("Font") { Picker("Font", selection: $own.style.look.font) { ForEach(Array(Set(Inspector.fonts + [own.style.look.font])).sorted(), id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(maxWidth: 220) }
            row("Letters") { HStack(spacing: 14) { colour("Letter colour", $own.style.look.color); Toggle("Italic", isOn: $own.style.look.italic); Toggle("Capitals", isOn: $own.style.look.uppercase) }.toggleStyle(.checkbox).font(.pulso(13)) }
            row("Size") { slider("Size", $own.style.look.size, 44...150) }
            row("Thickness") { slider("Thickness", $own.style.look.weight, -0.4...0.62) }
            row("Height") { slider("Height on the picture", $own.style.look.position, 0.2...0.8) }
            row("Side") { pick("Side", [(.left, "Left"), (.center, "Centre"), (.right, "Right")], $own.style.look.alignment) }
            row("Words arrive") { pick("Words arrive", Self.arrivals, Binding(get: { own.style.look.animation }, set: { own.style.look.animation = $0 })) }
            row("Most words") { Stepper("\(own.style.words) at once", value: $own.style.words, in: 3...16).font(.pulso(13)).fixedSize() }
            row("Camera") { pick("Camera", Self.motions, Binding(get: { own.style.motions.first ?? .still }, set: { own.style.motions = [$0]; own.style.movement = $0 == .still ? 0 : max(own.style.movement, 0.5) })) }
            row("Changes") { pick("Changes", Self.changes, Binding(get: { own.style.transition }, set: { own.style.transition = $0; own.style.transitionTime = $0 == .cut ? 0 : max(own.style.transitionTime, 0.5) })) }
            row("Each picture") { Stepper("\(own.style.shot.formatted(.number.precision(.fractionLength(0...1)))) seconds", value: $own.style.shot, in: 2...15, step: 0.5).font(.pulso(13)).fixedSize() }
            row("Music") { pick("Music", MusicMood.allCases.map { ($0, $0.rawValue.capitalized) }, $own.style.mood) }
        }
    }
    private func row<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View { GridRow { Text(t).font(.pulso(13)).foregroundStyle(Ink.soft).gridColumnAlignment(.leading); v() } }
    private func pick<T: Hashable>(_ t: String, _ all: [(T, String)], _ b: Binding<T>) -> some View { Picker(t, selection: b) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().fixedSize() }
    private func slider(_ t: String, _ b: Binding<Double>, _ r: ClosedRange<Double>) -> some View { Slider(value: b, in: r).frame(maxWidth: 220).accessibilityLabel(t) }
    private func colour(_ t: String, _ b: Binding<RGBA>) -> some View {
        ColorPicker(t, selection: Binding(get: { Color(.sRGB, red: b.wrappedValue.r, green: b.wrappedValue.g, blue: b.wrappedValue.b, opacity: b.wrappedValue.a) }, set: { c in
            if let n = NSColor(c).usingColorSpace(.sRGB) { b.wrappedValue = RGBA(red: n.redComponent, green: n.greenComponent, blue: n.blueComponent, alpha: b.wrappedValue.a) }
        }), supportsOpacity: false).labelsHidden().help(t).accessibilityLabel(t)
    }
}
