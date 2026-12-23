import PulsoKit
import SwiftUI

@main struct PulsoApp: App {
    init() { OwnFonts.load() }
    @NSApplicationDelegateAdaptor(Staying.self) private var staying
    @State private var model = AppModel()
    @AppStorage("look") private var look = "dark"
    private var editing: Bool { model.screen == .clips }
    var body: some Scene {
        Window("PULSO", id: "main") {
            Group {
                switch model.screen {
                case .home: HomeView()
                case .working: WorkingView()
                case .clips: ClipsView()
                case .create: CreateView()
                case .story: StoryView()
                }
            }
            .environment(model).frame(minWidth: 1040, minHeight: 700).background(Ink.room).foregroundStyle(Ink.text).tint(Ink.spoken).preferredColorScheme(look == "light" ? .light : look == "system" ? nil : .dark)
                .sheet(isPresented: $model.settingUp) { SetupView() }
                .onAppear { Staying.model = model }
                .task { if Tool.ffmpeg.path == nil || Tool.ytdlp.path == nil { model.settingUp = true } }
        }
        .windowStyle(.hiddenTitleBar).defaultSize(width: 1240, height: 800)
        .commands { CommandGroup(replacing: .appSettings) { Button("Setup…") { model.settingUp = true }.keyboardShortcut(",") }
            CommandGroup(replacing: .newItem) { Button("New project") { model.home() }.keyboardShortcut("n") }
            CommandGroup(after: .newItem) {
                Divider()
                Button("Make a Montage…") { model.planning = true }.keyboardShortcut("m", modifiers: [.command, .shift]).disabled(!editing || model.keptClips.count < 2 || model.exporting != nil)
                ForEach(EditorFile.Kind.allCases, id: \.self) { k in Button("Timeline for \(k.rawValue)…") { model.editorFile(k) }.disabled(!editing || model.keptClips.isEmpty) }
            }
            CommandMenu("Clip") {
                let c = editing ? model.clip : nil // only for what can be pressed. What a command does is looked up when it is pressed
                Button(c?.favourite == true ? "Remove from Favourites" : "Add to Favourites") { if let c = model.clip { model.favour(c) } }.disabled(c == nil)
                Button("Make a Copy") { if let c = model.clip { model.duplicate(c) } }.keyboardShortcut("d").disabled(c == nil)
                Button("Split Where the Preview Is") { if let c = model.clip, let t = model.playhead() { model.split(c, at: t) } }.keyboardShortcut("b").disabled(c == nil)
                Button("Join with the Next Clip") { if let c = model.clip { model.join(c) } }.keyboardShortcut("j").disabled(c.flatMap(model.following) == nil)
                Divider()
                Button("Remove This Copy") { if let c = model.clip { model.removeCopy(c) } }.disabled(c?.id.contains("+") != true)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { if let t = NSApp.keyWindow?.firstResponder as? NSTextView, t.undoManager?.canUndo == true { t.undoManager?.undo() } else { model.undo() } }.keyboardShortcut("z")
                Button("Redo") { if let t = NSApp.keyWindow?.firstResponder as? NSTextView, t.undoManager?.canRedo == true { t.undoManager?.redo() } else { model.redo() } }.keyboardShortcut("z", modifiers: [.command, .shift])
            } }
    }
}

struct Wordmark: View {
    var size: CGFloat = 20
    var body: some View { Text("PULSO").font(.pulso(size, .heavy)).tracking(size * 0.06).accessibilityAddTraits(.isHeader) }
}

struct HomeView: View {
    @Environment(AppModel.self) var model
    @State private var dropping = false
    var body: some View {
        @Bindable var m = model
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Wordmark()
                Spacer()
                Text("Welcome to PULSO.").font(.pulso(20, .semibold)).foregroundStyle(Ink.soft).padding(.bottom, 4)
                Text("What are we\ncreating today?").font(.pulso(54, .heavy)).lineSpacing(-6).padding(.bottom, 28)
                StartingPoints().padding(.bottom, 14)
                HStack(spacing: 10) {
                    TextField("Paste a video link or drop your media here\u{2026}", text: $m.link).textFieldStyle(.plain).font(.pulso(17)).onSubmit { if model.isChannel { model.watchChannel() } else if model.ready { model.start() } }
                        .onChange(of: m.link) { if !m.link.isEmpty { model.file = nil } }
                    if let f = model.file { Label(f.lastPathComponent, systemImage: "film").font(.pulso(13, .semibold)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220) }
                    Button("Choose a file") { model.chooseFile() }.buttonStyle(QuietButton())
                }
                .padding(.leading, 18).padding(.trailing, 10).frame(height: 58)
                .background(Ink.panel, in: RoundedRectangle(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).stroke(dropping ? Ink.spoken : Ink.raised, lineWidth: dropping ? 2 : 1) }
                Flow {
                    option("Clips") { Picker("", selection: Binding(get: { m.session.preferences.automatic ? 0 : m.session.preferences.count }, set: { m.session.preferences.automatic = $0 == 0; if $0 > 0 { m.session.preferences.count = $0 } })) { Text("Only the best").tag(0); Divider(); ForEach(Array(Set([1, 3, 5, 8, 10, 15, 20, 30] + [m.session.preferences.count])).sorted(), id: \.self) { Text("Up to \($0)").tag($0) } } }
                    option("Kind of video") { Picker("", selection: $m.session.preferences.focus) { ForEach(ContentFocus.allCases, id: \.self) { Text($0.label).tag($0) } } }
                    option("Spoken language") { LanguagePicker() }
                    option("Target length") { Picker("", selection: $m.session.preferences.target) { ForEach([15.0, 30, 45, 60, 90], id: \.self) { Text("\(Int($0)) seconds").tag($0) } } }
                    option("Shape") { Picker("", selection: $m.session.settings.aspect) { ForEach(AspectRatio.allCases, id: \.self) { Text($0.rawValue).tag($0) } } }
                    option("Captions") { StyleButton(kind: .captions) }
                    option("Opening title") { StyleButton(kind: .title) }
                }.padding(.top, 20)
                if model.isChannel {
                    HStack(spacing: 12) {
                        Button(model.addingChannel ? "Looking\u{2026}" : Channel.isPlaylist(model.link) ? "List its videos" : "Watch this channel") { model.watchChannel() }.buttonStyle(MainButton()).fixedSize().disabled(model.addingChannel)
                        Text(Channel.isPlaylist(model.link) ? "Its latest videos appear on the right, ready to clip." : "New videos appear on the right while PULSO is open. Nothing is downloaded until you choose one.").font(.pulso(13)).foregroundStyle(Ink.soft)
                    }.padding(.top, 26)
                } else { HStack(spacing: 12) {
                    Button("Find clips") { model.start() }.buttonStyle(MainButton()).fixedSize().disabled(!model.ready)
                    Button("Make the videos too") { model.autopilot = true; model.start() }.buttonStyle(QuietButton()).disabled(!model.ready).help("Goes from the link to finished videos without stopping. You can still change and export them again afterwards.")
                    Button("Add to queue") { model.enqueue() }.buttonStyle(QuietButton()).disabled(!model.ready).help("Makes the finished videos when the current work is done")
                }.padding(.top, 26) }
                if let p = model.problem { Label(p, systemImage: "exclamationmark.triangle.fill").font(.pulso(14)).foregroundStyle(Ink.alert).fixedSize(horizontal: false, vertical: true).padding(.top, 18).textSelection(.enabled)
                    if RemoteSource.isLimit(p) { Button("Open a video from this Mac") { model.problem = nil; model.chooseFile() }.buttonStyle(QuietButton()).padding(.top, 10) } }
                Spacer()
                HStack(spacing: 14) { Text("Everything runs on this Mac. Use videos you have permission to clip.").font(.pulso(12)).foregroundStyle(Ink.soft); Button("Setup") { model.settingUp = true }.buttonStyle(.plain).font(.pulso(12, .bold)).foregroundStyle(Ink.text) }
            }
            .padding(44).frame(maxWidth: .infinity, alignment: .leading)
            if !model.recent.isEmpty || !model.hidden.isEmpty || !model.queue.items.isEmpty || !model.channels.isEmpty { RecentList().frame(width: 300) }
        }
        .dropDestination(for: URL.self) { u, _ in let f = u.filter(\.isFileURL); guard !f.isEmpty else { return false }; model.take(f); return true } isTargeted: { dropping = $0 }
    }
    func option<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(t).font(.pulso(12, .semibold)).foregroundStyle(Ink.soft).fixedSize(); v().labelsHidden().fixedSize().frame(height: 32) }
    }
}

/// Languages this Mac can write down by itself. A link that names its own language wins over this.
struct LanguagePicker: View {
    @Environment(AppModel.self) var model
    @State private var all: [String] = []
    var body: some View {
        @Bindable var m = model
        Picker("Spoken language", selection: $m.session.locale) {
            ForEach(all.isEmpty ? [model.session.locale] : all, id: \.self) { Text(Locale.current.localizedString(forIdentifier: $0) ?? $0).tag($0) }
        }.disabled(model.session.preferences.focus == .recitation).help("For files, and for links that do not say their language")
        .task {
            // macOS writes en_US where PULSO has always saved en-US.
            var l = await AppleTranscriber.supportedLocales().map { $0.replacingOccurrences(of: "_", with: "-") }
            if !l.contains(model.session.locale) { l.append(model.session.locale) }
            all = l.sorted { (Locale.current.localizedString(forIdentifier: $0) ?? $0) < (Locale.current.localizedString(forIdentifier: $1) ?? $1) }
        }
    }
}

/// Ways to begin. Each one only sets sensible choices, and none of them has to be used.
struct StartingPoints: View {
    @Environment(AppModel.self) var model
    var body: some View {
        Flow(across: 18, down: 4) {
            way("Clips from any video", model.session.preferences.focus == .automatic) { model.session.preferences.focus = .automatic }
            way("Podcast or talk", model.session.preferences.focus == .conversation) { model.session.preferences.focus = .conversation }
            way("Gaming", model.session.preferences.focus == .gaming) { model.session.preferences.focus = .gaming }
            way("Stream", model.session.preferences.focus == .streamer) { model.session.preferences.focus = .streamer }
            way("Recitation", model.session.preferences.focus == .recitation) { model.session.preferences.focus = .recitation }
            Rectangle().fill(Ink.raised).frame(width: 1, height: 18).padding(.vertical, 5)
            way("New video", false) { model.brief = nil; model.problem = nil; model.screen = .create }
            way("Like another video", false) { model.brief = nil; model.startsWithReference = true; model.problem = nil; model.screen = .create }
            way("Reddit story", false) { model.problem = nil; model.screen = .story }
        }
    }
    func way(_ t: String, _ on: Bool, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Text(t).font(.pulso(14, on ? .bold : .medium)).foregroundStyle(on ? Ink.text : Ink.soft).padding(.vertical, 5).overlay(alignment: .bottom) { Capsule().fill(on ? Ink.spoken : .clear).frame(height: 2) }.fixedSize().contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct RecentList: View {
    @Environment(AppModel.self) var model
    @State private var search = ""
    @AppStorage("projectOrder") private var order = "opened"
    var shown: [Project] {
        let p = search.isEmpty ? model.recent : model.recent.filter { $0.title.localizedStandardContains(search) || model.makers[$0.id]?.localizedStandardContains(search) == true }
        return switch order { case "newest": p.sorted { $0.created > $1.created }; case "name": p.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }; case "longest": p.sorted { $0.info.duration > $1.info.duration }; default: p }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !model.queue.items.isEmpty { QueueList().padding(.bottom, 20) }
            if let c = model.stream { LiveView(card: c) }
            if !model.channels.isEmpty { ChannelList().padding(.bottom, 20) }
            HStack { Text("Projects").font(.pulso(15, .bold)); Spacer()
                Menu { Picker("Order", selection: $order) { Text("Last opened").tag("opened"); Text("Newest").tag("newest"); Text("Name").tag("name"); Text("Longest").tag("longest") }.pickerStyle(.inline)
                    if !model.hidden.isEmpty { Menu("Put back") { ForEach(model.hidden) { p in Button(p.title) { try? model.store.restore(p); model.reload() } } } }
                } label: { Image(systemName: "line.3.horizontal.decrease") }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24).accessibilityLabel("Order and removed projects")
            }.padding(.horizontal, 12)
            TextField("Search", text: $search).textFieldStyle(.plain).font(.pulso(13)).padding(.horizontal, 10).frame(height: 30).background(Ink.raised, in: RoundedRectangle(cornerRadius: 8)).padding(.horizontal, 12).padding(.vertical, 8)
            if shown.isEmpty, !search.isEmpty { Text("No project or channel is called \u{201C}\(search)\u{201D}.").font(.pulso(12)).foregroundStyle(Ink.soft).padding(.horizontal, 12) }
            ScrollView { LazyVStack(spacing: 2) { ForEach(shown) { p in
                let here = FileManager.default.fileExists(atPath: p.source.path)
                Button { model.open(p) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.title).font(.pulso(14, .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                        Text(here ? clock(p.info.duration) : "Original file is missing").font(.pulso(12)).foregroundStyle(here ? Ink.soft : Ink.alert)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(12).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!here)
                .contextMenu { Button("Remove from list") { try? model.store.hide(p); model.reload() } }
            } } }
        }.padding(.top, 48).padding(.horizontal, 12).background(Ink.panel)
    }
}

/// Channels being watched, with what they uploaded since.
struct ChannelList: View {
    @Environment(AppModel.self) var model
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Channels").font(.pulso(15, .bold))
            ForEach(model.channels) { c in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(c.name).font(.pulso(13, .semibold)).lineLimit(1); Spacer()
                        Menu {
                            Toggle("Make clips of new videos by itself", isOn: Binding(get: { c.byItself }, set: { model.setByItself(c.id, $0) }))
                            Button("Look now") { Task { await model.lookAtChannels() } }
                            Button("Stop watching") { model.stopWatching(c.id) }
                        } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24).accessibilityLabel("Choices for \(c.name)")
                    }
                    if c.fresh.isEmpty { Text(c.byItself ? "Nothing new. New videos are clipped by themselves." : "Nothing new").font(.pulso(12)).foregroundStyle(Ink.soft) }
                    ForEach(c.fresh.prefix(3)) { u in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(u.title).font(.pulso(13)).lineLimit(2)
                            HStack(spacing: 14) {
                                Button("Make clips") { model.clip(u, of: c.id) }.foregroundStyle(Ink.spoken)
                                Button("Not this one") { model.putAway(u, of: c.id) }.foregroundStyle(Ink.soft)
                            }.buttonStyle(.plain).font(.pulso(12, .semibold))
                        }
                    }
                    if c.fresh.count > 3 { Text("And \(c.fresh.count - 3) more").font(.pulso(12)).foregroundStyle(Ink.soft) }
                }
            }
        }.padding(.horizontal, 12)
    }
}

struct WorkingView: View {
    @Environment(AppModel.self) var model
    var order: [PulsoKit.Progress.Stage] { (model.importing ? [.importing] : []) + [.audio, .transcribing, .signals, .watching, .highlights, .titles] }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Wordmark(); Spacer()
            Text(model.sourceTitle).font(.pulso(34, .heavy)).lineLimit(2).padding(.bottom, 26)
            ForEach(order, id: \.self) { s in
                let st = model.stages[s], f = st?.fraction ?? 0, done = f >= 1 || later(s)
                HStack(spacing: 16) {
                    Text(s == .highlights && st != nil && !done ? model.step ?? s.rawValue : s.rawValue).lineLimit(1).minimumScaleFactor(0.7).font(.pulso(17, st != nil && !done ? .bold : .medium)).foregroundStyle(st == nil && !done ? Ink.soft.opacity(0.6) : Ink.text).frame(width: 290, alignment: .leading)
                    GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Ink.raised); Capsule().fill(done ? Ink.soft : Ink.spoken).frame(width: g.size.width * (done ? 1 : f)) } }.frame(height: 5)
                    Text(done ? "Done" : st == nil ? "" : "\(Int(f * 100))%").font(.pulso(14, .semibold)).monospacedDigit().foregroundStyle(Ink.soft).frame(width: 52, alignment: .trailing)
                }.frame(height: 38).accessibilityElement(children: .combine)
            }
            HStack(spacing: 16) {
                Button("Stop") { model.cancel() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                TimelineView(.periodic(from: .now, by: 1)) { c in let waiting = model.stages.isEmpty && !model.importing && c.date.timeIntervalSince(model.began) > 4
                    Text(waiting ? "Waiting to open the file. If macOS is asking about access to its folder, answer that first." : "\(model.leftover.map { Estimate.words($0) + ", " } ?? "")\(clock(c.date.timeIntervalSince(model.began))) so far. Finished steps are saved if you stop.").font(.pulso(13)).foregroundStyle(Ink.soft).monospacedDigit() }
            }.padding(.top, 26)
            Spacer()
        }.padding(44).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
    }
    func later(_ s: PulsoKit.Progress.Stage) -> Bool { order.firstIndex(of: s).map { i in order[(i + 1)...].contains { model.stages[$0] != nil } } ?? false }
}
