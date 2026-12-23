import PulsoKit
import SwiftUI

/// A video whose style is used for a new one. Only its measurements are kept, never its pictures, words or music.
@MainActor @Observable final class ReferenceModel {
    static let name = "Reference"
    var dna: ReferenceDNA?
    var direction = ReferenceDNA.Direction.closely { didSet { keep = direction.keeps } }
    var keep = ReferenceDNA.Direction.closely.keeps
    var link = ""
    var working: Double?
    var step = ""
    var problem: String?
    var library = Playbook()
    @ObservationIgnored var home: URL?
    private var task: Task<Void, Never>?
    var style: CreativeStyle? { dna?.style(direction, keeping: keep) }

    func choose() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.movie, .video]
        if p.runModal() == .OK, let u = p.url { read(u, name: u.deletingPathExtension().lastPathComponent) }
    }
    func readLink(_ home: URL) {
        let l = link.trimmingCharacters(in: .whitespaces); guard !l.isEmpty else { return }
        begin("Downloading the reference") { [weak self] in
            let v = try await RemoteSource.look(l)
            let u = try await RemoteSource.download(v, maxHeight: 1080, to: home.appending(path: "downloads")) { f in Task { @MainActor in self?.note(f * 0.5) } }
            await self?.now("Measuring its style")
            let d = try await ReferenceDNA.analyse(u, name: v.title) { f in Task { @MainActor in self?.note(0.5 + f * 0.5) } }
            await self?.finish(d)
        }
    }
    private func read(_ u: URL, name: String) {
        begin("Measuring its style") { [weak self] in
            let d = try await ReferenceDNA.analyse(u, name: name) { f in Task { @MainActor in self?.note(f) } }
            await self?.finish(d)
        }
    }
    private func begin(_ s: String, _ work: @escaping @Sendable () async throws -> Void) {
        task?.cancel(); problem = nil; working = 0; step = s
        task = Task { do { try await work() } catch is CancellationError {} catch { problem = error.localizedDescription }; working = nil }
    }
    private func note(_ f: Double) { if working != nil { working = max(working ?? 0, f) } }
    private func now(_ s: String) { step = s }
    private func finish(_ d: ReferenceDNA) {
        dna = d; link = ""; library.add(d)
        if let home { do { try library.save(home) } catch { problem = "The style was measured but could not be saved: \(error.localizedDescription)" } }
    }
    func open(_ h: URL) { home = h; library = Playbook.load(h) }
    func forget(_ id: UUID) { library.remove(id); if let home { try? library.save(home) } }
    func stop() { task?.cancel() }
}

struct ReferenceView: View {
    @Environment(AppModel.self) var app
    @Bindable var r: ReferenceModel
    let sample: CGImage?
    let shape: CGFloat
    let use: () -> Void
    let close: () -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .firstTextBaseline) { Text(r.dna == nil ? "Use the style of another video" : "Reference DNA").font(.pulso(24, .heavy)); Spacer(); Button("Back to styles", action: close).buttonStyle(QuietButton()) }
                if let w = r.working {
                    VStack(alignment: .leading, spacing: 8) { Text(r.step).font(.pulso(14, .semibold)); HStack(spacing: 12) { ProgressView(value: w).frame(maxWidth: 360); Button("Stop") { r.stop() }.buttonStyle(QuietButton()) } }
                } else if let d = r.dna { report(d) } else { ask }
                if let p = r.problem { Text(p).font(.pulso(13)).foregroundStyle(Ink.alert).fixedSize(horizontal: false, vertical: true) }
            }.padding(32).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }.onAppear { r.open(app.store.home) }
    }
    private var ask: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("PULSO measures the colours, camera, lettering, pacing and music, then makes a new video in that spirit. The pictures, words and music of the reference are never copied.").font(.pulso(14)).foregroundStyle(Ink.soft).frame(maxWidth: 520, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            Button("Choose a video") { r.choose() }.buttonStyle(MainButton())
            HStack {
                TextField("Or paste a link", text: $r.link).textFieldStyle(.plain).font(.pulso(15)).padding(10).background(Ink.raised, in: RoundedRectangle(cornerRadius: 10)).frame(maxWidth: 360).onSubmit { r.readLink(app.store.home) }.accessibilityLabel("Reference link")
                Button("Read link") { r.readLink(app.store.home) }.buttonStyle(QuietButton()).disabled(r.link.isEmpty)
            }
            if !r.library.saved.isEmpty {
                Text("Styles you measured before").font(.pulso(16, .bold)).padding(.top, 14)
                ForEach(r.library.saved) { s in
                    HStack(spacing: 12) {
                        Button { r.dna = s.dna } label: {
                            HStack(spacing: 12) {
                                HStack(spacing: 0) { ForEach(Array([s.dna.colour.palette.top, s.dna.colour.palette.bottom, s.dna.colour.palette.glow, s.dna.colour.palette.near].enumerated()), id: \.offset) { Color(red: $1.r, green: $1.g, blue: $1.b) } }.frame(width: 72, height: 26).clipShape(RoundedRectangle(cornerRadius: 5))
                                Text(s.dna.name).font(.pulso(14, .semibold)).lineLimit(1)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Spacer()
                        Button("Forget") { r.forget(s.id) }.buttonStyle(QuietButton())
                    }.frame(maxWidth: 520)
                }
            }
        }
    }
    private func report(_ d: ReferenceDNA) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Ink.raised.frame(width: 190, height: 190 / max(0.3, shape)).overlay { if let sample { Image(decorative: sample, scale: 1).resizable().scaledToFill() } else { ProgressView() } }.clipShape(RoundedRectangle(cornerRadius: 10))
                    Text("Your words in this style").font(.pulso(12)).foregroundStyle(Ink.soft)
                }.frame(width: 190)
                VStack(alignment: .leading, spacing: 10) {
                    Text(d.name).font(.pulso(15, .bold)).lineLimit(2)
                    HStack(spacing: 0) { ForEach(Array([d.colour.palette.top, d.colour.palette.bottom, d.colour.palette.glow, d.colour.palette.near].enumerated()), id: \.offset) { Color(red: $1.r, green: $1.g, blue: $1.b) } }.frame(height: 26).clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityLabel("Main colours")
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 7) {
                        ForEach(Array(d.report.enumerated()), id: \.offset) { _, l in GridRow { Text(l.0).font(.pulso(13)).foregroundStyle(Ink.soft); Text(l.1).font(.pulso(13, .semibold)).fixedSize(horizontal: false, vertical: true) } }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("How close should it be?").font(.pulso(16, .bold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(ReferenceDNA.Direction.allCases, id: \.self) { w in
                        Button { r.direction = w } label: { Text(w.rawValue).font(.pulso(13, r.direction == w ? .bold : .medium)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 9).background(Ink.raised, in: RoundedRectangle(cornerRadius: 8)).overlay { RoundedRectangle(cornerRadius: 8).stroke(r.direction == w ? Ink.spoken : .clear, lineWidth: 2) } }.buttonStyle(.plain).accessibilityAddTraits(r.direction == w ? .isSelected : [])
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("What to keep from the reference").font(.pulso(16, .bold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(ReferenceDNA.Trait.allCases, id: \.self) { t in Toggle(t.rawValue, isOn: Binding(get: { r.keep.contains(t) }, set: { if $0 { r.keep.insert(t) } else { r.keep.remove(t) } })).toggleStyle(.checkbox).font(.pulso(13)) }
                }
            }
            HStack { Button("Use this style", action: use).buttonStyle(MainButton()); Button("Choose another reference") { r.dna = nil }.buttonStyle(QuietButton()) }
        }
    }
}
