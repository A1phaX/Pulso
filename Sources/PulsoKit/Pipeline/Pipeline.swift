import CryptoKit
import Foundation
import NaturalLanguage

public struct Progress: Sendable {
    public enum Stage: String, Sendable, CaseIterable { case importing = "Downloading", audio = "Extracting audio", transcribing = "Transcribing", signals = "Listening for reactions", voices = "Telling voices apart", watching = "Reading the picture", highlights = "Finding highlights", titles = "Writing titles", rendering = "Rendering", verifying = "Checking" }
    public var stage: Stage
    public var fraction: Double
    public var detail: String
    public var resumed = false
    public init(stage: Stage, fraction: Double, detail: String, resumed: Bool = false) { self.stage = stage; self.fraction = fraction; self.detail = detail; self.resumed = resumed }
}

public struct ExportedClip: Codable, Sendable {
    public var candidate: Candidate
    public var video: URL, thumbnail: URL, srt: URL
    public var framing: String
    public var quality: QualityReport
}

public struct Pipeline: Sendable {
    public var store: Store
    public var transcriber: any Transcriber
    public var model: (any LanguageModel)?
    public var onProgress: @Sendable (Progress) -> Void
    /// Told each time another clip is completely finished, while the search goes on. Only clips that passed every check are in it.
    public var onClips: (@Sendable (Analysis) -> Void)?
    public init(store: Store, transcriber: any Transcriber = AppleTranscriber(), model: (any LanguageModel)? = AppleLanguageModel(), onProgress: @escaping @Sendable (Progress) -> Void = { _ in }) {
        self.store = store; self.transcriber = transcriber; self.model = model; self.onProgress = onProgress
    }

    public struct Analysis: Sendable { public var project: Project; public var transcript: Transcript; public var signals: Signals; public var sight = Sight(); public var outcome: Highlighter.Outcome
        /// Who speaks when, once that was asked for.
        public var turns: [Turn]?
        /// When results are on screen during a clip. The renderer shows the whole picture for those that a crop would cut.
        public func results(_ a: Double, _ b: Double) -> [ClosedRange<Double>] { sight.texts(a, b).filter { Timeline.isResult($0.text) && $0.size >= 0.07 }.map { $0.start...max($0.start, $0.end) }.sorted { $0.lowerBound < $1.lowerBound } }
        /// When the video shows sentences of its own, such as a fact card. A tall crop would cut them off.
        func cards(_ a: Double, _ b: Double) -> [ClosedRange<Double>] {
            let long = sight.texts(a - 4, b).filter { $0.size >= 0.022 && $0.text.split(separator: " ").count >= 4 }.sorted { $0.start < $1.start }
            var out: [(ClosedRange<Double>, Int)] = []
            for t in long { let r = (t.start - 4)...(max(t.start, t.end) + 2), n = t.text.split(separator: " ").count; if let l = out.last, r.lowerBound <= l.0.upperBound { out[out.count - 1] = (l.0.lowerBound...max(l.0.upperBound, r.upperBound), l.1 + n) } else { out.append((r, n)) } }
            return out.filter { $0.1 >= 8 }.map(\.0)
        }
        /// What is said in a clip, with the person's corrections.
        public func words(_ c: Candidate) -> [Word] {
            if let k = c.correction { return k.apply(transcript, c.start, c.end) }
            var w = transcript.words(from: c.start, to: c.end).map(\.readable)
            // "So how do you work through that?" is cut to begin at "how", which is now the first word of a sentence.
            if let f = w.first?.text, let l = f.first, l.isLowercase, f.dropFirst().allSatisfy({ !$0.isUppercase }) { w[0].text = l.uppercased() + f.dropFirst() }
            return w
        }
        /// The clip exactly as it is previewed and exported.
        public func job(_ c: Candidate, _ s: ExportSettings) -> RenderJob {
            var s = s; if let p = c.crop { s.framing = .manual; s.manualX = p.x; s.manualY = p.y; s.manualZoom = p.zoom }
            let words = words(c), shown = results(c.start, c.end)
            var skips: [ClosedRange<Double>] = []; s.style.lively = s.extras.emoji
            let human = signals.events(c.start, c.end).filter { SoundEvent.human.contains($0.kind) }
            let recited = outcome.focus == .recitation
            if s.extras.trims, !recited {
                // Laughter and results fill a pause with something worth seeing.
                skips = Tighten.short(start: c.start, end: c.end, words: words, keep: human.map { ($0.start - 0.2)...($0.end + 0.2) } + shown.map { ($0.lowerBound - 1)...($0.upperBound + 0.5) } + (outcome.focus == .gaming ? signals.events(c.start, c.end).filter { $0.kind == .action }.map { $0.start...$0.end } : []))
            }
            if s.tighten, !recited {
                let big = sight.texts(c.start, c.end).filter { $0.size >= 0.15 }.map { ($0.start - 1)...($0.end + 0.4) }
                let felt = human.map { ($0.start - 0.8)...($0.end + 0.8) }
                skips = Tighten.joined(skips, Tighten.cuts(start: c.start, end: c.end, words: words, keep: shown.map { ($0.lowerBound - 2)...($0.upperBound + 1) } + big + felt, opening: (s.titles && !c.title.isEmpty ? s.title.duration : 0) + 1))
            }
            var job = RenderJob(source: project.source, info: project.info, start: c.start, end: c.end, words: words, settings: s, title: s.extras.masked(c.title), results: shown, skips: skips)
            job.stickers = c.stickers ?? []
            if let l = s.extras.translate, let t = c.translated?[l], t.from == TranslatedWords.mark(words) { job.words = t.words; job.heard = words }
            if s.extras.voices, let turns { job.words = Voices.mark(job.words, turns) }
            // The strongest reactions, a few seconds apart.
            if s.extras.punch { for e in human.sorted(by: { $0.confidence > $1.confidence }) where e.start > c.start + 1 && e.start < c.end - 0.8 && !job.reactions.contains(where: { abs($0 - e.start) < 4 }) && job.reactions.count < 5 { job.reactions.append(e.start) } }
            job.protects = outcome.focus == .gaming || outcome.focus == .streamer
            job.game = outcome.focus == .gaming
            job.cards = cards(c.start, c.end)
            if job.protects { job.banners = sight.texts(c.start, c.end).filter { $0.size >= 0.1 && $0.end - $0.start < 9 && Eyes.isBanner($0.text) && !Timeline.isResult($0.text) }.map { $0.start...max($0.start, $0.end) } }
            return job
        }
    }

    static func digest(_ parts: Any...) -> String { SHA256.hash(data: Data(parts.map { "\($0)" }.joined(separator: "\u{1F}").utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() }
    public static func json<T: Encodable>(_ v: T) throws -> String { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return String(decoding: try e.encode(v), as: UTF8.self) }

    /// Returns the saved result when its inputs are unchanged, otherwise does the work and saves it.
    private func stage<T: Codable>(_ p: Project, _ key: String, _ s: Progress.Stage, _ fp: String, _ work: () async throws -> T) async throws -> T {
        if let done = try store.load(T.self, p, key, fingerprint: fp) { onProgress(Progress(stage: s, fraction: 1, detail: "", resumed: true)); return done }
        try Task.checkCancellation()
        onProgress(Progress(stage: s, fraction: 0, detail: ""))
        let t = Date(), v = try await work()
        try store.save(v, p, key, fingerprint: fp)
        log("\(p.id) \(key) finished in \(String(format: "%.1f", Date().timeIntervalSince(t))) s")
        onProgress(Progress(stage: s, fraction: 1, detail: ""))
        return v
    }

    public func analyze(_ source: URL, locale: String = "en-US", preferences: HighlightPreferences = .init(), title: String? = nil, origin: RemoteVideo? = nil) async throws -> Analysis {
        let info = try await probe(source)
        guard info.hasVideo else { throw PulsoError("\(source.lastPathComponent) has no video track.") }
        guard info.hasAudio else { throw PulsoError("\(source.lastPathComponent) has no audio track, so there is no speech to find highlights in.") }
        guard info.duration >= preferences.minimum else { throw PulsoError("This video is \(max(1, Int(info.duration))) seconds long. PULSO needs at least \(Int(preferences.minimum)) seconds to make a clip.") }
        let p = try store.project(for: source, title: title, info: info), wav = try store.folder(p).appending(path: "audio.wav")
        if let origin { try store.save(origin, p, "origin", fingerprint: "origin") }
        let channel = try origin?.uploader ?? store.load(RemoteVideo.self, p, "origin")?.uploader
        let chapters = try origin?.chapters ?? store.load(RemoteVideo.self, p, "origin")?.chapters ?? []
        let at = try FileManager.default.attributesOfItem(atPath: source.path)
        let src = Self.digest(at[.size] ?? 0, at[.modificationDate] ?? 0)
        @Sendable func tick(_ s: Progress.Stage) -> @Sendable (Double) -> Void { { [onProgress] in onProgress(Progress(stage: s, fraction: $0, detail: "")) } }

        // Chat comes in slowly, so it is fetched while the video is studied. A stream without it is clipped all the same.
        let watched: Task<Audience, Never>? = origin.flatMap { v in
            guard v.heat != nil || v.hasChat == true else { return nil }
            if let a = try? store.load(Audience.self, p, "audience", fingerprint: src + "a1") { return Task { a } }
            return Task { [store] in
                var a = v.hasChat == true ? (try? await RemoteSource.chat(v, seconds: min(1500, 120 + v.duration * 0.25))) ?? Audience() : Audience(); a.heat = v.heat ?? []
                if !Task.isCancelled { try? store.save(a, p, "audience", fingerprint: src + "a1") }
                return a
            }
        }
        defer { watched?.cancel() }
        if Recitation.applies(p.title, preferences.focus) {
            // Only the sound is studied. Saved under the same names, so the project opens like any other.
            let have = try store.load(Signals.self, p, "signals", fingerprint: src + "h2") != nil
            if !have { onProgress(Progress(stage: .audio, fraction: 0, detail: "")); try await extractAudio(source, to: wav, duration: info.duration, progress: tick(.audio)); onProgress(Progress(stage: .audio, fraction: 1, detail: "")) }
            defer { try? FileManager.default.removeItem(at: wav) }
            let signals = try await stage(p, "signals", .signals, src + "h2") { try await analyzeSignals(wav, progress: tick(.signals)) }
            let none = Transcript(locale: locale, engine: "none", words: []), key = Self.digest(src, try Self.json(preferences), p.title, "r1")
            try store.save(none, p, "transcript", fingerprint: key); try store.save([ScreenText](), p, "screen", fingerprint: key)
            let o = try await stage(p, "titles", .highlights, key) { Recitation.find(signals, duration: info.duration, title: p.title, preferences) }
            log("\(p.id) treated as a recitation: \(o.candidates.count) passages")
            return Analysis(project: p, transcript: none, signals: signals, sight: Sight(), outcome: o)
        }
        let transcriptKey = Self.digest(src, locale, transcriber.name)
        let haveAll = try store.load(Transcript.self, p, "transcript", fingerprint: transcriptKey) != nil && store.load(Signals.self, p, "signals", fingerprint: src + "h2") != nil
        if !haveAll { // the WAV is only a working file, so it is made again when needed and removed after
            onProgress(Progress(stage: .audio, fraction: 0, detail: ""))
            try await extractAudio(source, to: wav, duration: info.duration, progress: tick(.audio))
            onProgress(Progress(stage: .audio, fraction: 1, detail: ""))
            // A cut-off download still claims its full length, so what was really there is measured (16 kHz, 16-bit, mono).
            let real = Double((try FileManager.default.attributesOfItem(atPath: wav.path)[.size] as? Int) ?? 0) / 32000
            if real < info.audioDuration * 0.9 - 2 {
                try? FileManager.default.removeItem(at: wav)
                throw PulsoError("This file is incomplete. It should be \(clock(info.audioDuration)) long, but the sound stops at \(clock(real)). Download or copy it again.")
            }
        }
        // Different parts of the chip do these two, so they run side by side.
        async let listened = stage(p, "signals", .signals, src + "h2") { try await analyzeSignals(wav, progress: tick(.signals)) }
        var transcript = try await stage(p, "transcript", .transcribing, transcriptKey) { try await transcriber.transcribe(wav, locale: locale, progress: tick(.transcribing)) }
        let signals = try await listened
        // In a conversation it matters who asks and who answers. Only where the voice model is already on this Mac.
        let talk = info.duration > 300 && Highlighter.focus(preferences.focus, recording: Self.spoken(p.title), text: transcript.words.map(\.text).joined(separator: " "), signals) == .conversation
        let split: @Sendable () async throws -> [Turn]? = { [store] in
            defer { try? FileManager.default.removeItem(at: wav) }
            if let t = try store.load([Turn].self, p, "voices", fingerprint: src + "v1") { return t }
            guard talk, Voices.isReady else { return nil }
            do {
                if !FileManager.default.fileExists(atPath: wav.path) { try await extractAudio(source, to: wav, duration: info.duration) { _ in } }
                let t = Date(), v = try await Voices.split(wav); try store.save(v, p, "voices", fingerprint: src + "v1"); log("\(p.id) voices finished in \(String(format: "%.1f", Date().timeIntervalSince(t))) s"); return v
            } catch is CancellationError { throw CancellationError() } catch { log("\(p.id) voices not told apart: \(error.localizedDescription)"); return nil }
        }
        async let speakers = split()
        if !transcript.chatRead {
            let from = try store.load(RemoteVideo.self, p, "origin"), about = [p.title, channel ?? "", (from?.chapters ?? []).map(\.title).joined(separator: " ")].joined(separator: " ")
            let game = Highlighter.focus(preferences.focus, recording: Self.spoken(p.title), text: transcript.words.map(\.text).joined(separator: " "), signals)
            if game == .gaming || game == .streamer {
                let t = transcript.readingChat(known: about, live: from?.hasChat == true || from?.live == true)
                if t.chatRead { transcript = t; try store.save(t, p, "transcript", fingerprint: transcriptKey); log("\(p.id) \"Chad\" read as \"chat\", the viewers") }
            }
        }
        // Clips chosen from the words as first heard are chosen again.
        let wordsKey = transcript.chatRead ? transcriptKey + "chat" : transcriptKey

        // Text on screen changes slowly, so long recordings are sampled a little less often.
        // In a talk the picture hardly says anything, apart from an advertisement's card, which stays up for a while.
        let usual = min(4, max(2, info.duration / 900)), read = try store.load([ScreenText].self, p, "screen", fingerprint: Self.digest(src, usual, "t3")) != nil, step = talk && info.duration > 1200 && !read ? 8 : usual
        let sk = Self.digest(src, step, "t3"), begun = try store.load(Eyes.Part.self, p, "screen-part", fingerprint: sk) ?? Eyes.Part()
        let texts = try await stage(p, "screen", .watching, sk) { [store] in
            if begun.frames > 0 { log("\(p.id) reading the picture goes on at \(clock(Double(begun.frames) * step))") }
            let t = try await aside { try Eyes.texts(source, info: info, duration: info.duration, step: step, from: begun, keep: { try? store.save($0, p, "screen-part", fingerprint: sk) }, progress: tick(.watching)) }
            try store.save(Eyes.Part(), p, "screen-part", fingerprint: sk); return t
        }

        let turns = try await speakers
        let audience = if let watched { await watched.value } else { try store.load(Audience.self, p, "audience") ?? Audience() }
        let usable = preferences.useLanguageModel && model?.unavailableReason == nil ? model?.name ?? "none" : "none"
        let hk = Self.digest(wordsKey, src, try Self.json(preferences), preferences.avoid.map(\.rawValue).sorted(), usable, p.title, Tool.eyes.path != nil, channel ?? "", audience.heat.count, audience.chat.count, talk && Voices.isReady, "g34")
        let heard = transcript.sentences()
        // The first read is slow and does not depend on how clips are chosen afterwards, so it keeps its own version.
        let rk = Self.digest(wordsKey, src, try Self.json(preferences), preferences.avoid.map(\.rawValue).sorted(), usable, p.title, Tool.eyes.path != nil, channel ?? "", Double(heard.filter { !$0.isClear }.count) > Double(heard.count) * 0.05 ? "g17" : "g16")
        let dark = DarkMap()
        var early = Timeline(sentences: heard, signals: signals, sight: Sight(texts: texts), recording: Self.spoken(p.title)); early.channel = channel; early.chapters = chapters
        let desk = TitleDesk(early, recording: Self.spoken(p.title), model: preferences.useLanguageModel ? model : nil, look: { try await self.visualScore(source, info, $0) }), words = transcript
        if let onClips { desk.ready = { list in onClips(Analysis(project: p, transcript: words, signals: signals, sight: Sight(texts: texts), outcome: .init(candidates: list, notes: [], focus: .conversation, genre: { var g = Genre(); g.kind = .conversation; return g }()), turns: turns)) } }
        var outcome = try await stage(p, "highlights", .highlights, hk) {
            var h = Highlighter(preferences: preferences, model: model); h.audience = audience; h.turns = turns ?? []; h.found = { await desk.take($0) }; h.doing = { [onProgress] name, f in onProgress(Progress(stage: .highlights, fraction: f, detail: name)) }; let store = store
            h.memo = .init(load: { try? store.load([String: [Moment]].self, p, "reading", fingerprint: rk) }, save: { try store.save($0, p, "reading", fingerprint: rk) })
            var o = try await h.find(transcript, signals, duration: info.duration, recording: Self.spoken(p.title), channel: channel, chapters: chapters, sight: Sight(texts: texts), look: { ranges in
                try await scenes(p, source, ranges, duration: info.duration, key: src) { f in tick(.highlights)(0.5 + f * 0.3) }
            }, breaks: { a, b in
                try await dark.sections(source, a, b, duration: info.duration)
            }, progress: tick(.highlights))
            try await desk.finish()
            for i in o.candidates.indices { o.candidates[i].scores.visual = try await visualScore(source, info, o.candidates[i]) }
            // A clip that is mostly a dark screen where nothing moves, such as waiting after a loss, is worth less however loud it is. A recitation or a talk may well look like that.
            if o.focus == .gaming || o.focus == .streamer {
                var worth: [String: Double] = [:]
                for c in o.candidates { let e = try emptiness(source, info, c); worth[c.id] = c.scores.overall - max(0, e - 0.35) * 60; if e > 0.35 { log("dark and still \(c.id) \(Int(e * 100))%") } }
                o.candidates.sort { (worth[$0.id] ?? 0) > (worth[$1.id] ?? 0) }
            }
            if !o.candidates.isEmpty, Tool.eyes.path != nil, (o.focus ?? .conversation) != .conversation, (try? savedScenes(p, src))?.isEmpty != false { o.notes.append("The picture could not be described this time, so these clips were chosen from the sound, the speech and the text on screen.") }
            return o
        }
        let sight = Sight(texts: texts, scenes: try savedScenes(p, src).values.sorted { $0.start < $1.start })
        var line = Timeline(sentences: transcript.sentences(), signals: signals, sight: sight, recording: Self.spoken(p.title)); line.channel = channel; line.chapters = chapters
        let known = line
        outcome = try await stage(p, "titles", .titles, Self.digest(hk, "t30")) { // its own version, so better titles do not repeat the slow search
            var o = outcome
            for i in o.candidates.indices {
                if let m = desk.metadata(o.candidates[i].id) { o.candidates[i].metadata = m; continue }
                o.candidates[i].metadata = try await MetadataWriter.write(o.candidates[i], timeline: known, recording: Self.spoken(p.title), used: o.candidates[..<i].map(\.title), model: preferences.useLanguageModel ? model : nil)
                tick(.titles)(Double(i + 1) / Double(o.candidates.count))
            }
            return o
        }
        return Analysis(project: p, transcript: transcript, signals: signals, sight: sight, outcome: outcome, turns: try store.load([Turn].self, p, "voices", fingerprint: src + "v1"))
    }

    /// The last finished analysis of a project, whatever settings or version made it. Opening a project shows
    /// this straight away. Finding clips again is something the person asks for, never a surprise.
    public func saved(_ p: Project) throws -> Analysis? {
        guard let t = try store.load(Transcript.self, p, "transcript"), let s = try store.load(Signals.self, p, "signals"), let o = try store.load(Highlighter.Outcome.self, p, "titles") else { return nil }
        guard FileManager.default.fileExists(atPath: p.source.path) else { throw PulsoError("The video for this project is no longer at \(p.source.path). Put it back there to go on.") }
        let sight = Sight(texts: try store.load([ScreenText].self, p, "screen") ?? [], scenes: (try store.load([Int: SceneNote].self, p, "scenes") ?? [:]).values.sorted { $0.start < $1.start })
        return Analysis(project: p, transcript: t, signals: s, sight: sight, outcome: o, turns: try store.load([Turn].self, p, "voices"))
    }

    /// Finds a moment someone describes, in what is said, written on screen and already seen. Empty when nothing fits.
    public func search(_ a: Analysis, for wish: String, count: Int = 3) async throws -> [Candidate] {
        let origin = try store.load(RemoteVideo.self, a.project, "origin"), model = self.model?.unavailableReason == nil ? self.model : nil
        var line = Timeline(sentences: a.transcript.sentences(), signals: a.signals, sight: a.sight, recording: Self.spoken(a.project.title)); line.channel = origin?.uploader; line.chapters = origin?.chapters ?? []
        let near = NLEmbedding.sentenceEmbedding(for: .english), english = a.transcript.locale.hasPrefix("en")
        let ranked = Lookup.passages(wish, line) { q, t in english ? near.map { max(0, 1.3 - $0.distance(between: q.lowercased(), and: String(t.prefix(400)).lowercased())) } : nil }
        var best = Array(ranked.prefix(10).filter { $0.score > 0.15 })
        onProgress(Progress(stage: .highlights, fraction: 0.2, detail: wish))
        if let model, !best.isEmpty { let yes = try await model.holds(wish, best.map(\.text)); best = zip(best, yes).filter { $1 }.map(\.0) } else { best = best.filter { $0.score > 0.5 } }
        log("search \u{201C}\(wish)\u{201D}: \(ranked.prefix(5).map { "\(clock(line.sentences[$0.range.lowerBound].start)) \(String(format: "%.2f", $0.score))" }), kept \(best.count)")
        best = best.filter { $0.score >= best[0].score * 0.6 }
        guard !best.isEmpty else { return [] }
        // Neighbouring passages are one moment.
        var spans: [ClosedRange<Double>] = []
        for b in best { let r = line.sentences[b.range.lowerBound].start...line.sentences[b.range.upperBound].end; if spans.contains(where: { $0.overlaps(r) }) { continue }
            // Two passages that fit equally well and overlap both hold the moment, so it is where they meet.
            let meet = best.filter { $0.score >= b.score * 0.9 && $0.range != b.range }.map { line.sentences[$0.range.lowerBound].start...line.sentences[$0.range.upperBound].end }.first { $0.overlaps(r) && min($0.upperBound, r.upperBound) - max($0.lowerBound, r.lowerBound) > 6 }
            spans.append(meet.map { max($0.lowerBound, r.lowerBound) + 0.05...min($0.upperBound, r.upperBound) - 0.05 } ?? r)
        }
        var pref = HighlightPreferences(); pref.count = min(count, spans.count); pref.automatic = false; let focus = a.outcome.focus ?? .conversation; pref.focus = focus
        var h = Highlighter(preferences: pref, model: model); h.wanted = Array(spans.prefix(count)); h.genre = a.outcome.genre ?? Genre(); h.audience = try store.load(Audience.self, a.project, "audience") ?? Audience()
        var found = try await h.search(a.transcript, a.signals, duration: a.project.info.duration, recording: Self.spoken(a.project.title), channel: line.channel, chapters: line.chapters, focus: focus, sight: a.sight) { [onProgress] f in onProgress(Progress(stage: .highlights, fraction: 0.3 + 0.5 * f, detail: wish)) }.candidates
        for i in found.indices {
            found[i].metadata = try await MetadataWriter.write(found[i], timeline: line, recording: Self.spoken(a.project.title), used: a.outcome.candidates.map(\.title) + found[..<i].map(\.title), model: model)
            found[i].scores.visual = try await visualScore(a.project.source, a.project.info, found[i])
        }
        return found
    }

    private func savedScenes(_ p: Project, _ key: String) throws -> [Int: SceneNote] { try store.load([Int: SceneNote].self, p, "scenes", fingerprint: key + "e2") ?? [:] }

    /// Describes the footage in these ranges. Windows already described are kept, so asking for more clips is quick.
    private func scenes(_ p: Project, _ source: URL, _ ranges: [ClosedRange<Double>], duration: Double, key: String, progress: @escaping @Sendable (Double) -> Void) async throws -> [SceneNote] {
        var all = try savedScenes(p, key)
        let wanted = Set(ranges.flatMap { Array(Int($0.lowerBound / Eyes.window)...Int(max($0.lowerBound, $0.upperBound - 1) / Eyes.window)) }).filter { all[$0] == nil && Double($0) * Eyes.window < duration - 1 }.sorted()
        do {
            all.merge(try await Eyes.scenes(source, windows: wanted, duration: duration, progress: progress)) { _, n in n }
            try store.save(all, p, "scenes", fingerprint: key + "e2")
        } catch is CancellationError { throw CancellationError() } catch { log("eyes: continuing without scene descriptions: \(error)") }
        return all.values.sorted { $0.start < $1.start }
    }

    /// Further titles for one clip, checked the same way and different from those it already has.
    public func moreTitles(_ a: Analysis, _ c: Candidate) async throws -> [String] {
        var line = Timeline(sentences: a.transcript.sentences(), signals: a.signals, sight: a.sight, recording: Self.spoken(a.project.title))
        line.channel = try store.load(RemoteVideo.self, a.project, "origin")?.uploader; line.chapters = try store.load(RemoteVideo.self, a.project, "origin")?.chapters ?? []
        let have = Set(c.metadata.titles.map { $0.lowercased() })
        return try await MetadataWriter.write(c, timeline: line, recording: Self.spoken(a.project.title), used: [], avoid: c.metadata.titles, model: model).titles.filter { !have.contains($0.lowercased()) }
    }

    /// Looks at three moments: is someone visible, is it bright enough, is there detail.
    /// The share of a clip that is dark and motionless.
    func emptiness(_ source: URL, _ info: MediaInfo, _ c: Candidate) throws -> Double { Self.emptiness(try grids(source, info, c)) }
    /// Two small looks a second at the brightness of a clip.
    func grids(_ source: URL, _ info: MediaInfo, _ c: Candidate) throws -> [[Double]] {
        let r = try FrameReader(source, start: c.start, duration: c.duration, width: 160, height: max(2, info.height * 160 / max(1, info.width)), fps: 2); var grids: [[Double]] = []
        while let b = try r.next() { try Task.checkCancellation(); grids.append(lumaGrid(b)) }
        return grids
    }
    static func emptiness(_ g: [[Double]]) -> Double {
        guard g.count > 1 else { return 0 }
        let empty = zip(g, g.dropFirst()).filter { a, b in b.sorted()[b.count * 9 / 10] < 50 && zip(a, b).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(a.count) < 1.5 }
        return Double(empty.count) / Double(g.count - 1)
    }
    func visualScore(_ source: URL, _ info: MediaInfo, _ c: Candidate) async throws -> Double {
        var total = 0.0, n = 0.0
        for f in [0.1, 0.5, 0.9] {
            try Task.checkCancellation()
            let w = min(640, info.width)
            guard let b = try FrameReader(source, start: c.start + c.duration * f, duration: 0.5, width: w, height: max(2, info.height * w / max(1, info.width)), fps: 10).next() else { continue }
            let g = lumaGrid(b), mean = g.reduce(0, +) / Double(g.count), spread = (g.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(g.count)).squareRoot()
            total += (mean > 35 && mean < 225 ? 35 : 10) + min(25, spread) + (try detectFaces(b).isEmpty ? 10 : 40); n += 1
        }
        return n > 0 ? min(100, total / n) : 0
    }

    /// The clip with captions in the chosen language, made now when they are missing or no longer fit.
    public func translated(_ a: Analysis, _ c: Candidate, _ s: ExportSettings) async throws -> Candidate {
        guard let l = s.extras.translate, s.captions else { return c }
        let w = a.words(c); if c.translated?[l]?.from == TranslatedWords.mark(w) { return c }
        var c = c; c.translated = (c.translated ?? [:]).merging([l: try await CaptionTranslator.translate(w, from: a.transcript.locale, to: l)]) { $1 }; return c
    }

    /// Listens to the whole recording for who speaks when. Saved with the project, so it happens once.
    public func voices(_ a: Analysis) async throws -> [Turn] {
        if let t = a.turns { return t }
        let at = try FileManager.default.attributesOfItem(atPath: a.project.source.path), src = Self.digest(at[.size] ?? 0, at[.modificationDate] ?? 0)
        return try await stage(a.project, "voices", .voices, src + "v1") {
            let wav = FileManager.default.temporaryDirectory.appending(path: "pulso-voices-\(UUID().uuidString).wav"); defer { try? FileManager.default.removeItem(at: wav) }
            try await extractAudio(a.project.source, to: wav, duration: a.project.info.duration) { [onProgress] in onProgress(Progress(stage: .voices, fraction: $0 * 0.3, detail: "")) }
            return try await Voices.split(wav) { [onProgress] in onProgress(Progress(stage: .voices, fraction: 0.3 + $0 * 0.7, detail: "")) }
        }
    }

    public func export(_ a: Analysis, clips: [Candidate], settings: ExportSettings, to folder: URL, edit: String = "", numbers: [Int]? = nil) async throws -> [ExportedClip] {
        var out: [ExportedClip] = [], a = a
        if settings.extras.voices, settings.captions, a.outcome.focus != .recitation { a.turns = try await voices(a) }
        let link = try store.load(RemoteVideo.self, a.project, "origin")?.link
        let parts = FileManager.default.temporaryDirectory.appending(path: "pulso-parts-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
        // The next clip's part arrives while this clip is being made.
        var ahead: (index: Int, job: RenderJob, work: Task<URL?, any Error>)?
        defer { ahead?.work.cancel(); try? FileManager.default.removeItem(at: parts) }
        for (i, c) in clips.enumerated() {
            let c = try await translated(a, c, settings), number = numbers.map { $0[i] } ?? i
            let fp = Self.digest(c.id, a.transcript.words.count, try Self.json(settings), c.title, number, c.start, c.end, folder.path, try Self.json(c.correction), try Self.json(c.crop), try Self.json(c.stickers), try Self.json(c.translated), settings.extras.voices ? a.turns?.count ?? 0 : 0, "v24"), key = "export:\(c.id)" + (edit.isEmpty ? "" : ":\(edit)") // each edit of a clip has its own file to replace
            if let done = try store.load(ExportedClip.self, a.project, key, fingerprint: fp), FileManager.default.fileExists(atPath: done.video.path) {
                onProgress(Progress(stage: .rendering, fraction: Double(i + 1) / Double(clips.count), detail: c.title, resumed: true)); out.append(done); continue
            }
            let earlier = try? store.load(ExportedClip.self, a.project, key), base = Self.free(folder.appending(path: String(format: "%02d ", number + 1) + Self.safeName(c.title)), mine: earlier?.video), video = base.appendingPathExtension("mp4")
            var job = a.job(c, settings)
            try Self.room(for: Double(settings.bitrate + 192_000) / 8 * job.duration, in: [folder, FileManager.default.temporaryDirectory])
            if let link, settings.fine {
                onProgress(Progress(stage: .rendering, fraction: Double(i) / Double(clips.count), detail: "Getting a sharper picture for \(c.title)"))
                if let h = ahead, h.index == i, h.job.start == job.start, h.job.end == job.end { job.fine = try await withTaskCancellationHandler { try await h.work.value } onCancel: { h.work.cancel() } }
                else { ahead?.work.cancel(); job.fine = try await FinePart.shared.fetch(job, link: link, to: parts) }
                ahead = nil
                if i + 1 < clips.count { let j = a.job(clips[i + 1], settings); ahead = (i + 1, j, Task { try await FinePart.shared.fetch(j, link: link, to: parts) }) }
            }
            defer { if let f = job.fine { try? FileManager.default.removeItem(at: f) } }
            let r = try await ClipRenderer.render(job, to: video) { [onProgress] f in onProgress(Progress(stage: .rendering, fraction: (Double(i) + f) / Double(clips.count), detail: c.title)) }
            onProgress(Progress(stage: .verifying, fraction: Double(i) / Double(clips.count), detail: c.title))
            let q = try await QualityCheck.run(video, job: job, title: r.title, whole: r.framing == "whole picture", transcriber: transcriber, locale: a.transcript.locale)
            let jpg = base.appendingPathExtension("jpg"), srt = base.appendingPathExtension("srt")
            try await ClipRenderer.thumbnail(video, to: jpg, at: min(1.5, job.duration / 2))
            try CaptionLayout.srt(CaptionLayout.blocks(job.clipWords, style: settings.style).filter { !CaptionLayout.isGuess($0.words) }).write(to: srt, atomically: true, encoding: .utf8)
            // A cover is a bonus. A clip without one is still a finished clip.
            do { try await Cover.make(job, words: settings.extras.masked(c.metadata.thumbnailText), to: folder.appending(path: base.lastPathComponent + " cover.jpg")) } catch is CancellationError { throw CancellationError() } catch { log("cover: \(error)") }
            if let o = settings.extras.outro { try await Extras.append(o, to: video, settings) }
            let e = ExportedClip(candidate: c, video: video, thumbnail: jpg, srt: srt, framing: r.framing, quality: q)
            try store.save(e, a.project, key, fingerprint: fp)
            out.append(e)
        }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(out).write(to: folder.appending(path: "clips.json"))
        return out
    }

    /// The title as something a person wrote, or nothing. "Screen Recording 2026-12-23" and "Youtube-nWMEr3rL9_0-1080" name a file, and have ended up in titles as if they were people.
    static func spoken(_ t: String) -> String {
        let t = t.replacingOccurrences(of: #", part \d+$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if t.range(of: #"^(screen ?recording|screencast|bildschirm|untitled|obs|replay|capture|recording|vid|img|mov|dji|gopr|gh0|clip|video)[ _-]*[\d(_-]"#, options: [.regularExpression, .caseInsensitive]) != nil { return "" }
        if t.range(of: #"^[\d\s._:-]+$"#, options: .regularExpression) != nil { return "" }
        let one = !t.contains(" "), signs = t.filter { "_-.".contains($0) }.count, digits = t.filter(\.isNumber).count
        return one && digits > 0 && signs > 0 ? "" : t
    }

    /// Asked before a clip is made, so that a full disk does not show only after the work is done.
    static func room(for bytes: Double, in folders: [URL]) throws {
        let need = bytes * 1.15 + 5e6
        for f in folders {
            // The folder may not exist yet. The disk is the one its nearest parent is on.
            var u = f; while !FileManager.default.fileExists(atPath: u.path), u.path != "/" { u.deleteLastPathComponent() }
            // Disks in an older format, such as many USB sticks, report nothing for "important use".
            let v = try? URL(fileURLWithPath: u.path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeNameKey]), free = max(Double(v?.volumeAvailableCapacityForImportantUsage ?? 0), Double(v?.volumeAvailableCapacity ?? 0))
            guard v != nil, free < need else { continue }
            func size(_ b: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file) }
            throw PulsoError("Not enough free space on \(v?.volumeName ?? "the disk"). This clip needs about \(size(need)), and \(size(free)) is free. Make some space and export again. Clips that are already finished are kept.")
        }
    }
    /// A clip only takes the place of its own earlier export. Anything else with that name stays, and the new one gets a number.
    static func free(_ base: URL, mine: URL?) -> URL {
        func taken(_ b: URL) -> Bool { let v = b.appendingPathExtension("mp4"); return v.standardizedFileURL.path != mine?.standardizedFileURL.path && FileManager.default.fileExists(atPath: v.path) }
        if !taken(base) { return base }
        for n in 2...999 { let b = base.deletingLastPathComponent().appending(path: "\(base.lastPathComponent) \(n)"); if !taken(b) { return b } }
        return base.deletingLastPathComponent().appending(path: "\(base.lastPathComponent) \(UUID().uuidString.prefix(8))")
    }
    public static func safeName(_ s: String) -> String {
        let t = s.map { "/:\\?*\"<>|\n".contains($0) ? " " : String($0) }.joined().split(separator: " ").joined(separator: " ")
        return String(t.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
    }
}
