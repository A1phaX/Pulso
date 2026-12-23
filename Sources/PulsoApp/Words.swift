import PulsoKit
import SwiftUI

/// Every caption line of a clip, as it is broken on screen. Click a time to hear it, type to correct it.
struct WordsEditor: View {
    @Environment(AppModel.self) var model
    let clip: Candidate
    let player: PreviewPlayer
    var body: some View {
        let words = model.analysis?.words(clip) ?? [], style = model.session.settings.style
        let blocks = CaptionLayout.blocks(words, style: style), ranges = CaptionEditing.ranges(blocks)
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text("Caption lines").font(.pulso(14, .bold)); Spacer()
                if clip.correction != nil { Button("Back to what was heard") { var c = clip; c.correction = nil; model.update(c) }.buttonStyle(QuietButton()) } }
            Text("Correct a word and press Return. Names and numbers are worth a look. Lines PULSO could not make out stay out of the video until you correct them.").font(.pulso(12)).foregroundStyle(Ink.soft)
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { i, b in
                    let next = i + 1 < blocks.count
                    CaptionLine(time: b.start - clip.start, text: b.text.replacingOccurrences(of: "\n", with: " "), unsure: b.words.contains { $0.confidence < 0.35 }, hidden: CaptionLayout.isGuess(b.words),
                                play: { player.seek(player.job?.clipTime(b.start) ?? 0) },
                                save: { t in change(CaptionEditing.retype(words, ranges[i], t)) }) {
                        if CaptionLayout.isGuess(b.words) { Button("Show this line in the video") { var w = words; for k in ranges[i] { w[k].confidence = 1 }; change(w) }; Divider() }
                        Button("Join with the next line") { if next { change(CaptionEditing.join(words, ranges[i], ranges[i + 1])) } }.disabled(!next || !CaptionEditing.fits(b.words + blocks[min(i + 1, blocks.count - 1)].words, style))
                        Menu("Start a new line after") { ForEach(Array(b.words.dropLast().enumerated()), id: \.offset) { k, w in Button(w.text) { change(CaptionEditing.split(words, after: ranges[i].lowerBound + k)) } } }.disabled(b.words.count < 2)
                        Divider()
                        Button("Show 0.1 seconds earlier") { change(CaptionEditing.shift(words, ranges[i], by: -0.1)) }
                        Button("Show 0.1 seconds later") { change(CaptionEditing.shift(words, ranges[i], by: 0.1)) }
                    }
                }
            }
        }
    }
    func change(_ w: [Word]) { var c = clip; let o = clip.correction; c.correction = Correction(start: min(c.start, o?.start ?? c.start), end: max(c.end, o?.end ?? c.end), words: outside(o) + w); c.correction?.words.sort { $0.start < $1.start }; model.update(c) }
    /// Corrections made before the clip was cut shorter stay for when it is made longer again.
    func outside(_ o: Correction?) -> [Word] { (o?.words ?? []).filter { let m = ($0.start + $0.end) / 2; return m < clip.start || m >= clip.end } }
}

private struct CaptionLine<M: View>: View {
    let time: Double, text: String, unsure: Bool, hidden: Bool
    let play: () -> Void, save: (String) -> Void
    @ViewBuilder let menu: () -> M
    @State private var typed = ""
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 8) {
            Button(clock(max(0, time)), action: play).buttonStyle(.plain).font(.pulso(12, .semibold)).monospacedDigit().foregroundStyle(Ink.soft).frame(width: 34, alignment: .leading).help("Go to this line")
            TextField("Caption", text: $typed, axis: .vertical).textFieldStyle(.plain).font(.pulso(14)).focused($focused).onSubmit(commit).foregroundStyle(hidden ? Ink.soft : Ink.text)
            if hidden { Text("Not shown").font(.pulso(11)).foregroundStyle(Ink.soft).help("PULSO could not make out these words, so the video leaves them out. Correct the line to show it.") }
            Menu(content: menu) { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22).accessibilityLabel("Change this line")
        }
        .padding(.horizontal, 10).padding(.vertical, 7).background(focused ? Ink.raised : Ink.panel, in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .leading) { if unsure { Capsule().fill(Ink.alert).frame(width: 3).padding(.vertical, 6).help("PULSO is not sure it heard this right") } }
        .onAppear { typed = text }.onChange(of: text) { typed = text }.onChange(of: focused) { if !focused { commit() } }
    }
    func commit() { let t = typed.replacingOccurrences(of: "\n", with: " "); if t != text { save(t) } }
}
