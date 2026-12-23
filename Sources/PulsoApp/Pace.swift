import PulsoKit
import SwiftUI

/// How briskly every clip is edited, and the look of another video for them. Both only fill in settings that can be changed after.
struct PaceControls: View {
    @Environment(AppModel.self) var model
    @State private var reference = ReferenceModel()
    @State private var from: String?
    var body: some View {
        let now = EditingSpeed.of(model.session.settings)
        VStack(alignment: .leading, spacing: 8) {
            Text("Editing speed").font(.pulso(14, .bold))
            Picker("Editing speed", selection: Binding(get: { now }, set: { v in if let v { v.apply(to: &model.session.settings); from = nil } })) {
                if now == nil { Text(from == nil ? "Your own mix" : "Like the reference").tag(EditingSpeed?.none) }
                ForEach(EditingSpeed.allCases, id: \.self) { Text($0.rawValue).tag(EditingSpeed?.some($0)) }
            }.labelsHidden().fixedSize()
            Text(now?.about ?? (from == nil ? "Set by hand below" : "Follows the pace of the video you chose")).font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("Style of another video").font(.pulso(14, .bold))
            if let w = reference.working {
                Text(reference.step).font(.pulso(12)); HStack(spacing: 10) { ProgressView(value: w); Button("Stop") { reference.stop() }.buttonStyle(QuietButton()) }
            } else {
                HStack(spacing: 8) {
                    Button("Choose a video") { reference.choose() }.buttonStyle(QuietButton())
                    if !reference.library.saved.isEmpty { Menu("Measured before") { ForEach(reference.library.saved) { s in Button(s.dna.name) { use(s.dna) } } }.fixedSize() }
                }
            }
            Text(from.map { "Your clips now have the lettering, colour, pace and kind of music of \u{201C}\($0)\u{201D}. Undo brings back the look from before." } ?? "Gives your clips its lettering, colour, pace and kind of music. Nothing of the video itself is copied.").font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
            if let p = reference.problem { Text(p).font(.pulso(12)).foregroundStyle(Ink.alert).fixedSize(horizontal: false, vertical: true) }
        }
        .onAppear { reference.open(model.store.home) }
        .onChange(of: reference.dna) { if let d = reference.dna { use(d) } }
        .onDisappear { reference.stop() }
    }
    private func use(_ d: ReferenceDNA) { var s = model.session.settings; d.dress(&s); model.session.settings = s; from = d.name }
}
