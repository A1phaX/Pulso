import PulsoKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable final class StoryModel {
    struct Draft: Codable, Hashable { var text = "", tale = false, look = StoryLook() }
    var draft = Draft() 
    var pictures: [CGImage] = []
    var story = PostStory()
    var saved: URL?
    var problem: String?
    var drawing = false
    private var file: URL?
    func open(_ home: URL) { let f = home.appending(path: "story-draft.json"); file = f; if let d = try? JSONDecoder().decode(Draft.self, from: Data(contentsOf: f)) { draft = d } }
    func draw() async {
        saved = nil; if let file { try? JSONEncoder().encode(draft).write(to: file, options: .atomic) }
        let d = draft; try? await Task.sleep(for: .milliseconds(250)); guard !Task.isCancelled else { return }
        drawing = true; defer { drawing = false }
        let (s, i) = await Task.detached { let s = PostStory.read(d.text, d.tale ? .tale : .answers); return (s, StoryCards.images(s, d.look)) }.value
        if !Task.isCancelled { story = s; pictures = i }
    }
    func save() {
        let name = Pipeline.safeName(story.title.isEmpty ? "Story" : story.title), folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies/PULSO/Stories/\(name)")
        do { saved = try StoryCards.write(story, draft.look, to: folder).first; problem = nil } catch { problem = "The pictures could not be saved: \(error.localizedDescription)" }
    }
}

/// A Reddit story or thread as pictures. Nothing here touches a video.
struct StoryView: View {
    @Environment(AppModel.self) var app
    @State private var m = StoryModel()
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                Button { app.screen = .home } label: { Label("Projects", systemImage: "chevron.left") }.buttonStyle(QuietButton())
                Text("A Reddit story in pictures").font(.pulso(30, .heavy)).fixedSize(horizontal: false, vertical: true)
                ScrollView { VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        TextEditor(text: $m.draft.text).font(.pulso(15)).scrollContentBackground(.hidden).padding(10).frame(height: 230).background(Ink.panel, in: RoundedRectangle(cornerRadius: 10)).accessibilityLabel("The story")
                        Text("On the Reddit page, select from the title down to the last comment you want, copy, and paste it here. Plain text works too: the title first, then an empty line between answers.").font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
                    }
                    Picker("", selection: $m.draft.tale) { Text(PostStory.Kind.answers.rawValue).tag(false); Text(PostStory.Kind.tale.rawValue).tag(true) }.pickerStyle(.segmented).labelsHidden()
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                        GridRow { label("Picture"); Picker("Picture", selection: $m.draft.look.shape) { ForEach(StoryLook.Shape.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.labelsHidden().fixedSize() }
                        GridRow { label("Colour"); Picker("Colour", selection: $m.draft.look.light) { Text("Dark").tag(false); Text("Light").tag(true) }.labelsHidden().fixedSize() }
                        GridRow { label("Names"); Toggle("Names", isOn: $m.draft.look.names).toggleStyle(.switch).controlSize(.small).labelsHidden() }
                        GridRow { label("Counts"); Toggle("Votes and comments", isOn: $m.draft.look.counts).toggleStyle(.switch).controlSize(.small).labelsHidden() }
                        GridRow { label("Text size"); Slider(value: $m.draft.look.size, in: 0.8...1.5).accessibilityLabel("Text size") }
                        GridRow { label("Long text"); Picker("Long text", selection: $m.draft.look.lines) { Text("Short pictures").tag(10); Text("Medium pictures").tag(16); Text("Tall pictures").tag(24) }.labelsHidden().fixedSize() }
                        if m.draft.look.shape != .card { GridRow { label("Behind"); HStack { Button(m.draft.look.background?.lastPathComponent ?? "Choose a picture") { pick() }.buttonStyle(QuietButton()).lineLimit(1); if m.draft.look.background != nil { Button("Remove") { m.draft.look.background = nil }.buttonStyle(QuietButton()) } } } }
                    }
                } }.scrollIndicators(.never)
                if let p = m.problem { Text(p).font(.pulso(13)).foregroundStyle(Ink.alert).fixedSize(horizontal: false, vertical: true) }
                HStack(spacing: 10) {
                    Button(m.pictures.isEmpty ? "Save pictures" : m.pictures.count == 1 ? "Save 1 picture" : "Save \(m.pictures.count) pictures") { m.save() }.buttonStyle(MainButton()).fixedSize().disabled(m.pictures.isEmpty || m.drawing)
                    if let u = m.saved { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(QuietButton()) }
                }
            }.padding(.horizontal, 32).padding(.top, 48).padding(.bottom, 32).frame(width: 390, alignment: .leading)
            Group {
                if m.pictures.isEmpty { Text("The pictures appear here as you paste.").font(.pulso(15)).foregroundStyle(Ink.soft) }
                else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if m.pictures.count > StoryCards.most { Text("TikTok takes \(StoryCards.most) pictures in one post. This story has \(m.pictures.count), so it needs two posts.").font(.pulso(13)).foregroundStyle(Ink.alert) }
                            if m.draft.look.shape == .card { ForEach(Array(m.pictures.enumerated()), id: \.offset) { tile($0, $1).frame(maxWidth: 560) } }
                            else { LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 18)], spacing: 18) { ForEach(Array(m.pictures.enumerated()), id: \.offset) { tile($0, $1) } } }
                        }.padding(32).padding(.top, 16).frame(maxWidth: .infinity)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.panel.opacity(0.5))
        }
        .onAppear { m.open(app.store.home) }.task(id: m.draft) { await m.draw() }
    }
    func tile(_ n: Int, _ i: CGImage) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n + 1)").font(.pulso(13, .bold)).monospacedDigit().foregroundStyle(Ink.soft).frame(width: 22, alignment: .trailing)
            Image(decorative: i, scale: 1).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 8))
        }.accessibilityElement().accessibilityLabel("Picture \(n + 1)")
    }
    func label(_ t: String) -> some View { Text(t).font(.pulso(13)).gridColumnAlignment(.leading) }
    func pick() { let p = NSOpenPanel(); p.allowedContentTypes = [.image]; if p.runModal() == .OK { m.draft.look.background = p.url } }
}
