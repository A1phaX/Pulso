import AppKit
import PulsoKit
import SwiftUI

extension AppModel {
    /// Suggestions are written the first time they are looked at, and kept.
    func suggest(_ c: Candidate, again: Bool = false) async {
        guard let a = analysis, !suggesting.contains(c.id) else { return }
        if postsOf != a.project.id { posts = (try? store.load([String: PostIdeas].self, a.project, "posts")) ?? [:]; postsOf = a.project.id }
        guard again || posts[c.id] == nil else { return }
        suggesting.insert(c.id); defer { suggesting.remove(c.id) }; postProblem = nil
        do {
            let p = try await pipeline.postIdeas(a, c, title: c.title, before: again ? posts[c.id] : nil)
            guard analysis?.project.id == a.project.id else { return }
            posts[c.id] = p; keepPosts()
        } catch is CancellationError {} catch { postProblem = "The suggestions could not be written: \(error.localizedDescription)" }
    }
    func keepPosts() { if let a = analysis, postsOf == a.project.id { try? store.save(posts, a.project, "posts", fingerprint: "posts") } }
    func setPost(_ id: String, _ change: (inout PostIdeas) -> Void) { guard var p = posts[id] else { return }; change(&p); posts[id] = p; keepPosts() }
    func ready(_ p: PostIdeas, _ place: PostPlace, credit: Bool) -> PostPlace.Post {
        var m = ClipMetadata(); let x = session.settings.extras
        m.description = x.masked(p.description); m.hashtags = p.hashtags
        return place.post(m, title: x.masked(p.caption), credit: credit ? origin?.credit : nil)
    }
}

/// What to write when posting this clip. Nothing here is drawn into the video.
struct PostPanel: View {
    @Environment(AppModel.self) var model
    let clip: Candidate
    @AppStorage("platform") private var place = PostPlace.tiktok
    @AppStorage("postCredit") private var credit = true
    @State private var copied: String?
    @State private var tag = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("Platform", selection: $place) { ForEach(PostPlace.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden()
            if let p = model.posts[clip.id] {
                section(place == .shorts ? "Title" : "Caption", p.caption) {
                    field(place == .shorts ? "Title" : "Caption", \.caption)
                    if place == .shorts, p.caption.count > 100 { note("YouTube takes 100 characters, so the end is left out.") }
                    ForEach(p.others.filter { $0 != p.caption }, id: \.self) { o in
                        Button { model.setPost(clip.id) { x in x.others = [x.caption] + x.others.filter { $0 != o }; x.caption = o } } label: {
                            Text(o).font(.pulso(13)).foregroundStyle(Ink.soft).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).help("Use this one instead")
                    }
                }
                section("Description", p.description) { field("Description", \.description) }
                section("Hashtags", tags(p).joined(separator: " ")) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(tags(p), id: \.self) { t in
                            Button { model.setPost(clip.id) { $0.hashtags.removeAll { $0 == t } } } label: { HStack(spacing: 5) { Text(t).lineLimit(1); if p.hashtags.contains(t) { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Ink.soft) } } }
                                .buttonStyle(QuietButton()).disabled(!p.hashtags.contains(t)).help(p.hashtags.contains(t) ? "Take it out" : "YouTube marks short videos with it")
                        }
                    }
                    if p.hashtags.count < PostPlace.most {
                        TextField("Add a hashtag", text: $tag).textFieldStyle(.roundedBorder).frame(maxWidth: 200).onSubmit {
                            let t = "#" + tag.filter { $0.isLetter || $0.isNumber || $0 == "_" }; tag = ""; if t.count > 2 { model.setPost(clip.id) { if !$0.hashtags.contains(t) { $0.hashtags.append(t) } } } }
                    }
                    note("Chosen from what is said in the clip. PULSO cannot see what is trending today, so add a trending one if it really fits.")
                }
                if model.origin != nil { Toggle("Name the original video", isOn: $credit).toggleStyle(.checkbox).font(.pulso(13)) }
                HStack(spacing: 10) {
                    Button(copied == "all" ? "Copied" : "Copy everything") { copy(model.ready(p, place, credit: credit).all, "all") }.buttonStyle(MainButton())
                    Button("Suggest again") { Task { await model.suggest(clip, again: true) } }.buttonStyle(QuietButton()).disabled(model.suggesting.contains(clip.id))
                    if model.suggesting.contains(clip.id) { ProgressView().controlSize(.small) }
                }
                note("Only for the post. Nothing here is put into the video.")
            } else if let e = model.postProblem, !model.suggesting.contains(clip.id) {
                Text(e).font(.pulso(13)).foregroundStyle(Ink.alert).fixedSize(horizontal: false, vertical: true)
                Button("Try again") { Task { await model.suggest(clip) } }.buttonStyle(QuietButton())
            } else { HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Writing a caption, a description and hashtags").font(.pulso(13)).foregroundStyle(Ink.soft) } }
        }.task(id: clip.id) { await model.suggest(clip) }
    }
    private func tags(_ p: PostIdeas) -> [String] { place.tags(p.hashtags) }
    private func section<V: View>(_ t: String, _ text: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack { Text(t).font(.pulso(14, .bold)); Spacer(); Button(copied == t ? "Copied" : "Copy") { copy(model.session.settings.extras.masked(text), t) }.buttonStyle(QuietButton()).accessibilityLabel("Copy \(t.lowercased())") }
            v()
        }
    }
    private func field(_ t: String, _ k: WritableKeyPath<PostIdeas, String>) -> some View {
        TextField(t, text: Binding(get: { model.posts[clip.id]?[keyPath: k] ?? "" }, set: { v in model.setPost(clip.id) { $0[keyPath: k] = v } }), axis: .vertical)
            .textFieldStyle(.plain).font(.pulso(14)).lineSpacing(2).padding(10).background(Ink.raised, in: RoundedRectangle(cornerRadius: 8))
    }
    private func note(_ t: String) -> some View { Text(t).font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true) }
    private func copy(_ t: String, _ what: String) {
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string); copied = what
        Task { try? await Task.sleep(for: .seconds(1.5)); if copied == what { copied = nil } }
    }
}
