import AppKit
import Observation
import PulsoKit
import SwiftUI
import UniformTypeIdentifiers

/// Everything needed to pick a project up again exactly as it was left.
struct Session: Codable { var preferences: HighlightPreferences; var settings: ExportSettings; var locale: String
    /// The ready-made edit in use, and the person's own settings to go back to.
    var version: String?, own: ExportSettings? }
/// `dropped` holds what the person unticked, so clips found later start ticked instead of being silently left out.
struct Edits: Codable { var kept: Set<String> = []; var clips: [String: Candidate] = [:]; var dropped: Set<String>?
    /// Copies and halves the person made.
    var extra: [Candidate]? }
/// What undo goes back to.
struct Moment: Equatable { var clips: [Candidate], kept: Set<String>, settings: ExportSettings, version: String? }

@MainActor @Observable final class AppModel {
    enum Screen: Equatable { case home, working, clips, create, story }
    var screen = Screen.home
    var link = ""
    var file: URL?
    var session = Session(preferences: HighlightPreferences(), settings: ExportSettings(), locale: "en-US")
    var recent: [Project] = []
    var hidden: [Project] = []
    let queue: WorkQueue
    var channels: [Channel] = []
    var addingChannel = false
    private let gate = Gate()
    func waitTurn() async throws { try await gate.enter() }
    func leaveTurn() { gate.exit() }
    /// Goes on to the finished videos without stopping at the list of clips.
    var autopilot = false
    /// What to do with a sound file or pictures dropped on the first screen.
    var brief: Brief?
    var startsWithReference = false
    var problem: String?

    var stages: [PulsoKit.Progress.Stage: (fraction: Double, resumed: Bool)] = [:]
    var importing = false
    var sourceTitle = ""
    var began = Date()

    var analysis: Pipeline.Analysis?
    /// Where the video came from, when it came from a link.
    var origin: RemoteVideo?
    var clips: [Candidate] = []
    var kept: Set<String> = []
    var current: String?
    var exporting: (fraction: Double, detail: String)?
    var exported: [ExportedClip] = []
    /// Clips asked for one by one: the ones still to come, the one being made, and where the finished ones are.
    var waiting: [String] = []
    /// Clips are shown already while the search for more goes on.
    var more = false
    private var study: Task<Void, Never>?
    var making: String?
    /// Words to post each clip with, by clip, for the project in `postsOf`.
    var posts: [String: PostIdeas] = [:]
    var postsOf: String?
    var suggesting: Set<String> = []
    var postProblem: String?
    var saved: [String: URL] = [:]
    var exportFolder: URL?
    var writing: String?
    /// What is being looked for, and how the last search ended.
    var finding: String?
    var found: String?
    var kitChanges = 0
    /// Families, with fonts the person added since PULSO opened.
    var fonts: [String] = Inspector.fonts
    /// Languages macOS can translate this video's captions into, and one it still has to download.
    var languages: [String] = []
    var fetching: String?
    var translating = false
    var listening = false
    var settingUp = false
    var planning = false
    /// Where the preview stands, for the menu bar. The preview sets it.
    @ObservationIgnored var playhead: () -> Double? = { nil }
    /// Length of the video being worked on, 0 while unknown, and when each step began.
    private var length = 0.0
    private var since: [PulsoKit.Progress.Stage: Date] = [:]
    private var pace: Estimate = UserDefaults.standard.data(forKey: "pace").flatMap { try? JSONDecoder().decode(Estimate.self, from: $0) } ?? Estimate()
    var leftover: Double? { length > 0 && stages[.importing].map { $0.0 >= 1 } != false ? pace.left(video: length, done: stages.mapValues(\.0)) : nil }
    var wantsVoices = false
    var montage: URL?
    /// The finished videos are open, and whether they are edits of one clip.
    var watching = false
    var comparing = false

    /// The choices for new videos, set aside while an older project shows its own.
    private var usual: Session?
    let store: Store
    private var task: Task<Void, Never>?
    /// A stream being recorded and clipped while it is on.
    var stream: LiveCard?
    @ObservationIgnored var streaming: Task<Void, Never>?
    @ObservationIgnored var recording: Live.Tape?

    init() {
        do { store = try Store() } catch { fatalError("PULSO could not open its library: \(error.localizedDescription)") }
        queue = WorkQueue(store.home)
        reload()
        queue.run = { [weak self] i, tell in guard let self else { throw CancellationError() }; return try await self.finish(i, tell) }
        queue.go()
        channels = (try? JSONDecoder().decode([Channel].self, from: Data(contentsOf: channelFile))) ?? []
        // Looking is one small request for each channel. It only happens while PULSO is open.
        Task { [weak self] in while let self { if self.looking.due() { await self.lookAtChannels() }; try? await Task.sleep(for: .seconds(300)) } }
    }
    func reload() {
        recent = (try? store.projects()) ?? []; hidden = (try? store.hidden()) ?? []
        for q in recent where makers[q.id] == nil { makers[q.id] = (try? store.load(RemoteVideo.self, q, "origin"))?.uploader ?? "" }
    }
    /// The channel each project came from, for the search.
    private(set) var makers: [String: String] = [:]
    var clip: Candidate? { clips.first { $0.id == current } }
    var keptClips: [Candidate] { clips.filter { kept.contains($0.id) } }
    var ready: Bool { file != nil || RemoteSource.isLink(link.trimmingCharacters(in: .whitespaces)) }

    /// What the search is doing right now, as the search itself reports it.
    private(set) var step: String?
    private func note(_ p: PulsoKit.Progress) {
        Task { @MainActor in
            if p.stage == .rendering || p.stage == .verifying { if exporting != nil { exporting = (p.fraction, (p.stage == .verifying ? "Checking " : p.detail.hasPrefix("Getting ") ? "" : "Rendering ") + p.detail) } }
            else {
                stages[p.stage] = (p.fraction, p.resumed)
                if !p.detail.isEmpty, p.stage == .highlights { step = p.fraction >= 1 ? nil : p.detail }
                if p.resumed { since[p.stage] = nil } else if p.fraction >= 1, let s = since.removeValue(forKey: p.stage) { pace.learn(p.stage, video: length, took: Date().timeIntervalSince(s)); UserDefaults.standard.set(try? JSONEncoder().encode(pace), forKey: "pace") } else if since[p.stage] == nil, p.fraction < 1 { since[p.stage] = Date() }
            }
        }
    }
    /// What would be cut off by quitting now, in a word or two. Nil when nothing is going on.
    var unfinished: String? { screen == .working || more ? "studying a video" : exporting != nil ? "making your videos" : gate.busy ? "working on the queue" : nil }
    var pipeline: Pipeline { Pipeline(store: store, onProgress: { [weak self] p in Task { @MainActor in self?.note(p) } }) }

    func open(_ p: Project) {
        if let s = try? store.load(Session.self, p, "session") { if usual == nil { usual = session }; session = s }
        file = p.source; link = ""; problem = nil; exported = []; saved = [:]; exportFolder = nil
        do { if let a = try pipeline.saved(p) { sourceTitle = p.title; show(a); return } } catch { problem = error.localizedDescription; file = nil; return }
        start(title: p.title)
    }
    /// Runs the analysis again with the current choices. Edited clips are kept for when the same moment is found.
    func findAgain() { guard let a = analysis else { return }; file = a.project.source; link = ""; start(title: a.project.title) }
    func start(title: String? = nil) {
        let link = link.trimmingCharacters(in: .whitespaces), file = file, s = session
        importing = file == nil; stages = [:]; since = [:]; length = 0; problem = nil; exported = []; saved = [:]; exportFolder = nil; began = Date()
        sourceTitle = title ?? file?.deletingPathExtension().lastPathComponent ?? link; screen = .working
        task = Task {
            do {
                try await gate.enter(); defer { gate.exit() }
                began = Date()
                var src = file, name = title, from: RemoteVideo?, s = s
                if src == nil {
                    let v = try await RemoteSource.look(link, live: true)
                    if v.live == true { goLive(v, s); self.link = ""; screen = .home; return }
                    sourceTitle = v.title; name = v.title; from = v; length = v.duration
                    if !Recitation.applies(v.title, s.preferences.focus) { s.locale = try await AppleTranscriber.locale(for: v.language, chosen: s.locale) }
                    src = try await RemoteSource.download(v, maxHeight: 1080, to: store.home.appending(path: "downloads")) { [weak self] f in Task { @MainActor in self?.note(.init(stage: .importing, fraction: f, detail: "")) } }
                }
                if length == 0, let src { length = (try? await probe(src))?.duration ?? 0 }
                var work = pipeline; let mine = s
                work.onClips = { [weak self] a in Task { @MainActor in self?.arrive(a, mine) } }
                let a = try await work.analyze(src!, locale: s.locale, preferences: s.preferences, title: name, origin: from)
                if more { add(a); more = false; study = nil; reload(); if autopilot { autopilot = false; Task { self.export() } }; return }
                study = nil
                // What a recitation needs is not what the next video needs.
                if a.outcome.focus == .recitation, usual == nil { usual = session }
                s.settings.suit(a.outcome.focus, a.outcome.genre?.kind); session = s
                try store.save(s, a.project, "session", fingerprint: "session")
                show(a); if autopilot { autopilot = false; Task { self.export() } }
            } catch is CancellationError { if !more { screen = .home } } catch { problem = error.localizedDescription; if !more { screen = .home } }
            more = false; study = nil; reload()
        }
        study = task
    }
    var version: String? { get { session.version } set { session.version = newValue } }
    private var own: ExportSettings? { get { session.own } set { session.own = newValue } }
    /// Another finished clip, while the search goes on. The first one opens the clips.
    private func arrive(_ a: Pipeline.Analysis, _ s: Session) {
        guard study != nil, screen == .working || more else { return }
        if !more {
            var s = s; s.settings.suit(a.outcome.focus, a.outcome.genre?.kind); session = s; try? store.save(s, a.project, "session", fingerprint: "session")
            show(a); more = true; return
        }
        add(a)
    }
    private func add(_ a: Pipeline.Analysis) {
        let e = try? store.load(Edits.self, a.project, "edits"); analysis = a
        for c in a.outcome.candidates where !clips.contains(where: { $0.id == c.id }) { clips.append(e?.clips[c.id] ?? c); if e?.dropped?.contains(c.id) != true { kept.insert(c.id) } }
    }
    private func show(_ a: Pipeline.Analysis) {
        session.settings.suit(a.outcome.focus, a.outcome.genre?.kind) // only touches what was left on automatic
        let e = try? store.load(Edits.self, a.project, "edits")
        analysis = a; origin = try? store.load(RemoteVideo.self, a.project, "origin")
        recallLayout(); finding = nil; found = nil
        clips = a.outcome.candidates.map { e?.clips[$0.id] ?? $0 }
        for x in e?.extra ?? [] { let root = Self.root(x.id); clips.insert(x, at: (clips.lastIndex { Self.root($0.id) == root } ?? clips.count - 1) + 1) }
        past = []; future = []
        kept = Set(clips.map(\.id)).subtracting(e?.dropped ?? [])
        current = clips.first?.id; screen = .clips
    }
    func cancel() { waiting = []; task?.cancel() }
    func home() { waiting = []; making = nil; more = false; study?.cancel(); study = nil; task?.cancel(); analysis = nil; exporting = nil; if let u = usual { session = u; usual = nil }; file = nil; link = ""; screen = .home; reload() }

    func update(_ c: Candidate) {
        guard let i = clips.firstIndex(where: { $0.id == c.id }) else { return }
        clips[i] = c; saveEdits()
    }
    func toggle(_ id: String) { if kept.remove(id) == nil { kept.insert(id) }; saveEdits() }
    func saveEdits() {
        guard let a = analysis else { return }
        // Only real edits are stored, and edits to clips not shown now are left alone.
        var all = (try? store.load(Edits.self, a.project, "edits"))?.clips ?? [:]
        let found = Dictionary(a.outcome.candidates.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        for c in clips where !c.id.contains("+") { all[c.id] = (try? Pipeline.json(c)) == (try? found[c.id].map(Pipeline.json)) ? nil : c }
        let shown = Set(clips.map(\.id)), before = (try? store.load(Edits.self, a.project, "edits"))?.dropped ?? []
        try? store.save(Edits(kept: kept, clips: all, dropped: before.subtracting(shown).union(shown.subtracting(kept)), extra: clips.filter { $0.id.contains("+") }), a.project, "edits", fingerprint: "edits")
    }
    // MARK: Undo

    private var past: [Moment] = []
    private var future: [Moment] = []
    @ObservationIgnored private var lastChange = Date.distantPast
    @ObservationIgnored private var restoring = false
    @ObservationIgnored private var lastKind: [Bool] = []
    var canUndo: Bool { screen == .clips && !past.isEmpty }
    var canRedo: Bool { screen == .clips && !future.isEmpty }
    var moment: Moment { Moment(clips: clips, kept: kept, settings: session.settings, version: version) }
    /// Dragging a slider or typing a title is one step, not a hundred.
    func changed(from old: Moment) {
        if restoring { restoring = false; return }
        guard analysis != nil else { return }
        let now = moment, what = [old.settings != now.settings, old.version != now.version, old.kept != now.kept, old.clips.count != now.clips.count, old.clips.map(\.metadata) != now.clips.map(\.metadata), old.clips.map(\.correction) != now.clips.map(\.correction), old.clips.map(\.crop) != now.clips.map(\.crop)]
        let same = what == lastKind; lastKind = what
        if !same || Date().timeIntervalSince(lastChange) > 0.8 || past.isEmpty { past.append(old); if past.count > 100 { past.removeFirst() } }
        future = []; lastChange = Date()
    }
    func undo() { guard let m = past.popLast() else { return }; future.append(moment); go(to: m) }
    func redo() { guard let m = future.popLast() else { return }; past.append(moment); go(to: m) }
    private func go(to m: Moment) {
        guard m != moment else { return }
        restoring = true; lastChange = .distantPast; clips = m.clips; kept = m.kept; session.settings = m.settings; version = m.version
        if !clips.contains(where: { $0.id == current }) { current = clips.first?.id }
        saveEdits(); saveSettings()
    }

    // MARK: Copies, halves and joins

    static func root(_ id: String) -> String { String(id.prefix { $0 != "+" }) }
    private func insert(_ c: Candidate, after id: String) { let i = clips.firstIndex { $0.id == id } ?? clips.count - 1; clips.insert(c, at: i + 1); kept.insert(c.id); current = c.id; saveEdits() }
    private func copy(_ c: Candidate) -> Candidate { var n = c; n.id = Self.root(c.id) + "+" + UUID().uuidString.prefix(6).lowercased(); return n }
    func duplicate(_ c: Candidate) { insert(copy(c), after: c.id) }
    /// Cuts a clip in two at a moment in the recording. Both parts need to be long enough to watch.
    func split(_ c: Candidate, at t: Double) { guard t - c.start >= 3, c.end - t >= 3 else { return }; var a = c, b = copy(c); a.end = t; b.start = t; update(a); insert(b, after: c.id) }
    /// The clip that carries on where this one stops, when the two would still make one clip.
    func following(_ c: Candidate) -> Candidate? { clips.filter { $0.id != c.id && $0.start >= c.start && $0.start - c.end < 15 && $0.end > c.end && $0.end - c.start <= 180 }.min { $0.start < $1.start } }
    func join(_ c: Candidate) { guard let n = following(c) else { return }; var a = c; a.end = n.end; if a.correction == nil { a.correction = n.correction } else if let m = n.correction { a.correction = Correction(start: a.correction!.start, end: m.end, words: a.correction!.words + m.words.filter { w in w.start >= a.correction!.end }) }; if n.id.contains("+") { clips.removeAll { $0.id == n.id } }; kept.remove(n.id); update(a) }
    func removeCopy(_ c: Candidate) { guard c.id.contains("+") else { return }; clips.removeAll { $0.id == c.id }; kept.remove(c.id); if current == c.id { current = clips.first?.id }; saveEdits() }
    func favour(_ c: Candidate) { var n = c; n.favourite = c.favourite == true ? nil : true; update(n) }

    // MARK: Channels

    private var channelFile: URL { store.home.appending(path: "channels.json") }
    private func keepChannels() { try? JSONEncoder().encode(channels).write(to: channelFile, options: .atomic) }
    var isChannel: Bool { file == nil && Channel.isLink(link) }
    func watchChannel() {
        let l = link; addingChannel = true; problem = nil
        Task {
            defer { addingChannel = false }
            do { let c = try await Channel.find(l); if !channels.contains(where: { $0.id == c.id }) { channels.append(c); keepChannels() }; if link == l { link = "" } } catch { problem = error.localizedDescription }
        }
    }
    /// Kept between starts, so opening PULSO often does not ask a site often.
    private var looking: Channel.Pace {
        get { (UserDefaults.standard.data(forKey: "channelPace")).flatMap { try? JSONDecoder().decode(Channel.Pace.self, from: $0) } ?? .init() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "channelPace") }
    }
    func lookAtChannels() async {
        guard !channels.isEmpty else { return }
        var refused = false; defer { looking.looked(refused: refused) }
        for id in channels.map(\.id) {
            guard var c = channels.first(where: { $0.id == id }) else { continue }
            do { try await c.refresh() } catch { log("channels: \(c.name): \(error.localizedDescription)"); refused = true; break } // the other channels would only be refused too
            // The person may have changed or removed it in the meantime.
            guard let i = channels.firstIndex(where: { $0.id == id }) else { continue }
            channels[i].uploads = c.uploads; keepChannels()
            if channels[i].byItself { for u in channels[i].fresh.reversed() { clip(u, of: id) } }
        }
    }
    func clip(_ u: Channel.Upload, of id: String) { queue.add(.init(name: u.title, link: u.link, file: nil, session: usual ?? session)); putAway(u, of: id) }
    func putAway(_ u: Channel.Upload, of id: String) { if let i = channels.firstIndex(where: { $0.id == id }) { channels[i].handled.insert(u.id); keepChannels() } }
    func setByItself(_ id: String, _ on: Bool) { if let i = channels.firstIndex(where: { $0.id == id }) { channels[i].byItself = on; keepChannels() } }
    func stopWatching(_ id: String) { channels.removeAll { $0.id == id }; keepChannels() }

    // MARK: Queue

    func enqueue() {
        let l = link.trimmingCharacters(in: .whitespaces); guard ready else { return }
        queue.add(.init(name: file?.deletingPathExtension().lastPathComponent ?? l, link: l, file: file, session: session)); link = ""; file = nil
    }
    private func finish(_ i: WorkQueue.Item, _ tell: @escaping @Sendable (String, Double) -> Void) async throws -> (URL, String) {
        try await gate.enter(); defer { gate.exit() }
        let pipe = Pipeline(store: store, onProgress: { p in tell(p.stage == .rendering || p.stage == .verifying ? "\(p.stage.rawValue): \(p.detail)" : p.stage.rawValue, p.fraction) })
        var src = i.file, name: String?, from: RemoteVideo?, s = i.session
        if src == nil {
            let v = try await RemoteSource.look(i.link); name = v.title; from = v; queue.rename(i.id, v.title); if !Recitation.applies(v.title, s.preferences.focus) { s.locale = try await AppleTranscriber.locale(for: v.language, chosen: s.locale) }
            src = try await RemoteSource.download(v, maxHeight: 1080, to: store.home.appending(path: "downloads")) { tell("Downloading \(v.title)", $0) }
        }
        let a = try await pipe.analyze(src!, locale: s.locale, preferences: s.preferences, title: name, origin: from)
        s.settings.suit(a.outcome.focus, a.outcome.genre?.kind); try store.save(s, a.project, "session", fingerprint: "session"); reload()
        let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies/PULSO/\(Pipeline.safeName(a.project.title))")
        guard !a.outcome.candidates.isEmpty else { return (folder.deletingLastPathComponent(), "No clip was good enough") }
        let done = try await pipe.export(a, clips: a.outcome.candidates, settings: s.settings, to: folder), bad = done.filter { !$0.quality.passed }.count
        return (folder, "\(done.count) \(done.count == 1 ? "clip" : "clips") made. " + (bad == 0 ? "All checks passed" : "\(bad) need a look"))
    }

    func pickCaptions(_ s: CaptionStyle? = nil, automatic: Bool = false) {
        session.settings.captions = automatic || s != nil; session.settings.automaticLook = automatic
        if let s { session.settings.style = s.placed(like: session.settings.style) } else if automatic { session.settings.suit(analysis?.outcome.focus, analysis?.outcome.genre?.kind) }
        saveSettings()
    }
    func pickTitle(_ s: TitleStyle? = nil, automatic: Bool = false) {
        session.settings.titles = automatic || s != nil; session.settings.automaticTitle = automatic
        let old = session.settings.title
        if var s { s.duration = old.duration; s.position = old.position; session.settings.title = s } else if automatic { session.settings.suit(analysis?.outcome.focus, analysis?.outcome.genre?.kind) }
        saveSettings()
    }
    func saveSettings() { if let a = analysis { try? store.save(session, a.project, "session", fingerprint: "session") } }

    func job(_ c: Candidate) -> RenderJob? {
        analysis.map { $0.job(c, session.settings) }
    }
    /// Asks the on-device model for more titles and puts them behind the current one.
    func moreTitles(_ c: Candidate) {
        guard let a = analysis, writing == nil else { return }
        writing = c.id; problem = nil
        Task {
            do {
                let new = try await pipeline.moreTitles(a, c)
                if new.isEmpty { problem = "No new title passed the accuracy checks. Try editing one by hand." }
                if var now = clips.first(where: { $0.id == c.id }) { now.metadata.titles = [now.title] + new + now.metadata.titles.dropFirst(); update(now) }
            } catch { problem = "More titles could not be written: \(error.localizedDescription)" }
            writing = nil
        }
    }
    /// One clip on its own, whatever is ticked. More can be asked for while it is being made.
    func download(_ c: Candidate) {
        guard making != c.id, !waiting.contains(c.id) else { return }
        waiting.append(c.id); if exporting == nil { next() }
    }
    private func next() {
        guard let a = analysis, exporting == nil, !waiting.isEmpty else { return }
        let id = waiting.removeFirst()
        guard let k = clips.firstIndex(where: { $0.id == id }) else { return next() }
        let c = clips[k], set = session.settings, folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies/PULSO/\(Pipeline.safeName(a.project.title))")
        exporting = (0, more ? "Starts when the search is done" : "Starting"); making = id; problem = nil
        task = Task {
            do {
                try await gate.enter(); defer { gate.exit() }
                let new = try await pipeline.export(a, clips: [c], settings: set, to: folder, numbers: [k])
                exported = exported.filter { $0.candidate.id != id } + new; exportFolder = folder; comparing = false; saved[id] = new.first?.video
            } catch is CancellationError {} catch { problem = error.localizedDescription }
            exporting = nil; making = nil; next()
        }
    }
    func export() {
        guard let a = analysis, !keptClips.isEmpty else { return }
        let numbers = clips.indices.filter { kept.contains(clips[$0].id) }
        let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies/PULSO/\(Pipeline.safeName(a.project.title))"), list = keptClips, set = session.settings
        exporting = (0, more ? "Starts when the search is done" : "Starting"); exported = []; problem = nil
        task = Task {
            do { try await gate.enter(); defer { gate.exit() }; exported = try await pipeline.export(a, clips: list, settings: set, to: folder, numbers: numbers); for e in exported { saved[e.candidate.id] = e.video }; exportFolder = folder; comparing = false }
            catch is CancellationError {} catch { problem = error.localizedDescription }
            exporting = nil; next()
        }
    }
    /// The edit in use, and the person's own settings to return to.
    func use(_ v: Variation?) {
        if version == nil { own = session.settings }
        version = v?.name; session.settings = v?.settings(own ?? session.settings, for: analysis?.outcome.focus) ?? own ?? session.settings; if v == nil { own = nil }; saveSettings()
    }
    /// One clip in each edit, in folders side by side.
    func exportVersions(_ c: Candidate) {
        guard let a = analysis, exporting == nil else { return }
        let base = version == nil ? session.settings : own ?? session.settings, folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies/PULSO/\(Pipeline.safeName(a.project.title))/Versions")
        exporting = (0, more ? "Starts when the search is done" : "Starting"); exported = []; problem = nil
        task = Task {
            do {
                try await gate.enter(); defer { gate.exit() }
                var all: [ExportedClip] = []
                for v in Variation.all { all += try await pipeline.export(a, clips: [c], settings: v.settings(base, for: a.outcome.focus), to: folder.appending(path: v.name), edit: v.name) }
                exported = all; exportFolder = folder; comparing = true; watching = true
            } catch is CancellationError {} catch { problem = error.localizedDescription }
            exporting = nil
        }
    }
    func montage(_ m: Montage) {
        guard let a = analysis, exporting == nil, keptClips.count > 1 else { return }
        let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies/PULSO/\(Pipeline.safeName(a.project.title))"), list = keptClips, set = session.settings
        exporting = (0, more ? "Starts when the search is done" : "Starting"); problem = nil; montage = nil
        task = Task {
            do { try await gate.enter(); defer { gate.exit() }; montage = try await pipeline.montage(a, clips: list, m, settings: set, to: folder) }
            catch is CancellationError {} catch { problem = error.localizedDescription }
            exporting = nil
        }
    }
    /// The cuts of the ticked clips as a timeline for another editor.
    func editorFile(_ k: EditorFile.Kind) {
        guard let a = analysis, !keptClips.isEmpty else { return }
        let p = NSSavePanel(); p.nameFieldStringValue = "\(Pipeline.safeName(a.project.title)).\(k.ending)"; p.message = "The file points to your video, so keep the video where it is."
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try EditorFile.make(keptClips.map { (a.job($0, session.settings), $0) }, project: a.project.title, k).write(to: u, atomically: true, encoding: .utf8); NSWorkspace.shared.activateFileViewerSelecting([u]) } catch { problem = "The timeline could not be saved: \(error.localizedDescription)" }
    }
    func addFont() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.font]; p.allowsMultipleSelection = true; p.message = "Use fonts you have a licence for. PULSO keeps its own copy."
        guard p.runModal() == .OK else { return }
        do { var new: [String] = []; for u in p.urls { new += try OwnFonts.add(u) }; fonts = Array(Set(fonts + new)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }; if let f = new.first { session.settings.style.font = f; session.settings.title.font = f; session.settings.automaticLook = false; session.settings.automaticTitle = false; saveSettings() } } catch { problem = error.localizedDescription }
    }
    func listLanguages() { guard let l = analysis?.transcript.locale else { return }; Task { languages = await CaptionTranslator.languages(from: l) } }
    /// Sets the caption language. macOS asks before it downloads one it does not have.
    func speak(_ l: String?) {
        guard let l, let a = analysis else { session.settings.extras.translate = nil; saveSettings(); return }
        Task { if await CaptionTranslator.isInstalled(l, from: a.transcript.locale) { session.settings.extras.translate = l; saveSettings(); translate() } else { fetching = l } }
    }
    /// Translates the clip being looked at, so the preview shows what the export will.
    func translate() {
        guard let a = analysis, let c = clip, session.settings.extras.translate != nil, !translating else { return }
        translating = true
        Task {
            do { let n = try await pipeline.translated(a, c, session.settings); if n.translated != c.translated, var now = clips.first(where: { $0.id == c.id }) { now.translated = n.translated; update(now) } } catch { problem = error.localizedDescription; session.settings.extras.translate = nil }
            translating = false; if clip?.id != c.id { translate() }
        }
    }
    /// Turns a colour for each speaker on or off. The voice model is only fetched after the person says yes.
    func tellApart(_ on: Bool) {
        if on, !Voices.isReady { wantsVoices = true; return }
        session.settings.extras.voices = on; saveSettings(); listen()
    }
    func fetchVoices() {
        listening = true
        Task { do { try await Voices.fetch(); listening = false; tellApart(true) } catch { listening = false; problem = error.localizedDescription } }
    }
    func listen() {
        guard let a = analysis, session.settings.extras.voices, a.turns == nil, !listening, a.outcome.focus != .recitation else { return }
        listening = true
        Task {
            do { let t = try await pipeline.voices(a); if analysis?.project.id == a.project.id { analysis?.turns = t } } catch { problem = error.localizedDescription; session.settings.extras.voices = false }
            listening = false; if analysis?.project.id != a.project.id { listen() }
        }
    }
    func chooseFile() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.movie, .video, .audio, .image, .init(filenameExtension: "mkv")!, .init(filenameExtension: "webm")!]; p.allowsMultipleSelection = true
        if p.runModal() == .OK { take(p.urls) }
    }
    /// Sorts out what was given: one video to clip, several for the queue, or sound and pictures for a new video.
    func take(_ u: [URL]) {
        func has(_ f: URL, _ t: UTType) -> Bool { UTType(filenameExtension: f.pathExtension)?.conforms(to: t) ?? false }
        let sound = u.filter { has($0, .audio) }, pictures = u.filter { has($0, .image) }, videos = u.filter { !has($0, .audio) && !has($0, .image) }
        problem = nil; link = ""
        if videos.count > 1 { for v in videos { file = v; enqueue() }; return }
        if let v = videos.first { file = v; return }
        var b = Brief(); b.pictures = pictures; b.voice = sound.first; brief = b; screen = .create
    }
    /// Finished videos, captions, pictures and texts in one file.
    func zip() {
        guard let f = exportFolder, !zipping else { return }
        let to = f.deletingLastPathComponent().appending(path: f.lastPathComponent + ".zip"); zipping = true
        Task {
            let bad = await Task.detached { () -> String? in
                let part = to.deletingPathExtension().appendingPathExtension("part.zip"); try? FileManager.default.removeItem(at: part)
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", f.path, part.path]
                do { try p.run(); p.waitUntilExit(); guard p.terminationStatus == 0 else { return "The ZIP could not be written. Check the free space." }
                    _ = try FileManager.default.replaceItemAt(to, withItemAt: part); return nil } catch { return error.localizedDescription }
            }.value
            zipping = false; if let bad { problem = bad } else { NSWorkspace.shared.activateFileViewerSelecting([to]) }
        }
    }
    var zipping = false
}
