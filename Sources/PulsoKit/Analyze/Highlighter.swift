import Foundation
import NaturalLanguage

/// Turns a transcript and audio signals into ranked, distinct clip candidates.
public struct Highlighter: Sendable {
    public var preferences: HighlightPreferences
    public var model: (any LanguageModel)?
    public init(preferences: HighlightPreferences, model: (any LanguageModel)?) { self.preferences = preferences; self.model = model }

    /// The lowest contextual quality score a clip may have.
    static let gate = 48.0
    /// Hours of talk hold more good parts than anyone needs, so a conversation can afford to be stricter.
    static func gate(_ f: ContentFocus) -> Double { f == .conversation ? 55 : gate }

    public struct Outcome: Codable, Sendable {
        public var candidates: [Candidate]
        /// Anything the person should know, such as windows the model declined to read.
        public var notes: [String]
        /// What the recording was taken to be.
        public var focus: ContentFocus? = nil
        public var genre: Genre? = nil
        /// Parts that sell something, none of which may be in a clip.
        public var adverts: [Advert]? = nil
    }

    // MARK: Vocabulary

    static let fillers: Set<String> = ["um", "uh", "er", "like", "so", "and", "but", "yeah", "okay", "ok", "well", "right", "anyway", "or", "because", "also", "then"]
    static let dangling: Set<String> = ["he", "she", "it", "they", "that", "those", "these", "him", "her", "them", "which", "it's", "that's", "he's", "she's", "they're"]
    static let striking: Set<String> = ["never", "secret", "insane", "crazy", "unbelievable", "shocked", "shocking", "suddenly", "worst", "best", "biggest", "nobody", "impossible", "truth", "wrong", "actually", "honestly", "literally", "died", "lost", "won", "million", "billion", "hate", "love", "terrified", "scared", "mistake", "changed", "realized", "wait", "weird", "illegal", "fired", "quit"]

    /// Things players and streamers say when something has just happened. "Clip that" is a request from the source.
    static let outbursts: [(String, Double)] = [("clip that", 2.2), ("clip it", 2.0), ("did you see that", 1.2), ("did you just", 0.9), ("no way", 0.8), ("oh my god", 0.7), ("oh my gosh", 0.7), ("what the", 0.7), ("are you kidding", 0.9), ("are you serious", 0.9), ("you're joking", 0.9), ("let's go", 0.6), ("i can't believe", 1.0), ("i cannot believe", 1.0), ("how did", 0.5), ("get out of here", 0.6), ("i'm dead", 0.7), ("i'm crying", 0.7), ("we did it", 0.8), ("i did it", 0.8), ("that's not fair", 0.7), ("one shot", 0.5), ("clutch", 0.7), ("glitch", 0.7), ("cheating", 0.6), ("what did you say", 0.9), ("say that again", 0.8)]

    /// Works out what the recording is from its title, its words and its sounds.
    public static func focus(_ wanted: ContentFocus, recording: String, text: String, _ sig: Signals) -> ContentFocus {
        if wanted != .automatic { return wanted }
        let game: Set<String> = ["gta", "fortnite", "minecraft", "roblox", "valorant", "warzone", "fifa", "gaming", "gameplay", "ranked", "lobby", "respawn", "boss", "checkpoint", "speedrun", "controller", "loot", "sniper", "headshot", "lap", "quest", "npc", "xp", "noob", "multiplayer", "round", "match", "enemy", "enemies", "spawn", "grenade"]
        let live: Set<String> = ["chat", "stream", "streaming", "streamer", "live", "irl", "subs", "donation", "donated", "vs", "challenge", "bro", "reacts", "prank", "guys"]
        func hits(_ t: String, _ v: Set<String>) -> Int { Timeline.words(t).filter(v.contains).count }
        let minutes = max(1, Double(sig.loudness.count) * Signals.step / 60), action = sig.events.filter { $0.kind == .action }.count, people = sig.events.filter { SoundEvent.human.contains($0.kind) }.count
        let g = Double(hits(recording, game)) * 3 + Double(hits(text, game)) / minutes + Double(action) / minutes, l = Double(hits(recording, live)) * 3 + Double(hits(text, live)) / minutes + Double(people) / minutes
        if g >= 2, g >= l * 0.7 { return .gaming }
        // An audience laughs and claps at a talk as well. Without a word of streaming in it, sounds alone do not make it a stream.
        let spoken = Double(hits(recording, live)) * 3 + Double(hits(text, live)) / minutes
        return l >= 2 && spoken >= 0.5 ? .streamer : .conversation
    }

    /// Whether the picture shows a game: words that only games write on screen, or one of them when the talk is about playing as well.
    static func showsGame(_ screen: [String], about: String = "") -> Bool {
        let only: Set<String> = ["eliminated", "elimination", "eliminations", "respawn", "respawning", "spectating", "killstreak", "killed", "xp", "lobby", "headshot", "loadout", "deathmatch", "assist", "matchmaking", "gg"]
        let seen = screen.flatMap { Set(Timeline.words($0)).intersection(only) }
        let playing = !Set(Timeline.words(about)).isDisjoint(with: ["gameplay", "gaming", "game", "games", "videogame"])
        return Set(seen).count >= 2 && seen.count >= 3 || playing && seen.count >= 2
    }

    // MARK: Fitting a moment to natural boundaries

    /// Chooses the sentence range that keeps `core` intact, lands near the target length, and begins and ends cleanly.
    /// `story` is how far the same story reaches around the core. Growing toward the target inside it is free,
    /// leaving part of its opening out costs a little, and padding with another subject costs more than a short clip.
    func fit(_ core: ClosedRange<Int>, _ s: [Sentence], story: ClosedRange<Int>? = nil, within limits: ClosedRange<Int>? = nil) -> ClosedRange<Int>? {
        let p = preferences, limits = limits ?? 0...max(0, s.count - 1)
        // A section that ends early may leave less than the usual minimum, but never less than the person's own.
        let least = limits.count < s.count ? min(p.flexMinimum, p.minimum) : p.flexMinimum
        guard !s.isEmpty, core.lowerBound >= 0, core.upperBound < s.count else { return nil }
        func cost(_ i: Int, _ j: Int) -> Double {
            let d = s[j].end - s[i].start
            var c = abs(d - p.target) / p.target * 1.4 + openingPenalty(s[i], after: i > 0 ? s[i - 1] : nil) + (s[j].isComplete ? 0 : 0.7) + (Self.pointsAhead(s[j].text) ? 0.5 : 0)
            if j + 1 < s.count, Self.takesBack(s[j + 1].text) { c += j + 1 <= limits.upperBound ? 4 : 1 }
            if j + 1 < s.count { c -= min(0.2, max(0, s[j + 1].start - s[j].end) * 0.15) } // a pause after the end is a natural stop
            if i <= j { for k in i..<j { c += max(0, s[k + 1].start - s[k].end - 1.5) * 0.12 } } // dead air inside
            return c
        }
        var best: (Double, ClosedRange<Int>)?
        func consider(_ i: Int, _ j: Int, _ extra: Double) {
            let d = s[j].end - s[i].start
            guard limits.lowerBound <= i, j <= limits.upperBound, d >= least * 0.98, d <= p.flexMaximum else { return }
            let c = cost(i, j) + extra
            if best == nil || c < best!.0 { best = (c, i...j) }
        }
        let coreLength = s[core.upperBound].end - s[core.lowerBound].start
        if coreLength <= p.flexMaximum {
            var i = core.lowerBound
            while i >= 0, s[core.upperBound].end - s[i].start <= p.flexMaximum {
                var j = core.upperBound
                while j < s.count, s[j].end - s[i].start <= p.flexMaximum {
                    var extra = 0.0
                    if let story {
                        let a = min(story.lowerBound, core.lowerBound), b = max(story.upperBound, core.upperBound)
                        extra = max(0, s[a].start - s[i].start) * 0.12 + max(0, s[i].start - s[a].start) * 0.03 + max(0, s[j].end - s[b].end) * 0.12 + max(0, s[b].end - s[j].end) * 0.08
                    }
                    consider(i, j, extra); j += 1
                }
                i -= 1
            }
        } else {
            // Longer than a clip may be: keep the payoff, and as much of the setup as fits.
            for j in core { for i in core.lowerBound...j { consider(i, j, Double(core.upperBound - j) * 0.35) } }
        }
        return best?.1
    }

    func openingPenalty(_ s: Sentence, after prev: Sentence?) -> Double {
        guard let first = s.words.first?.bare else { return 1 }
        var c = 0.0
        if Self.fillers.contains(first) { c += 0.25 }
        if Self.dangling.contains(first) { c += 0.35 }
        if s.words.count < 3 { c += 0.15 }
        if let prev, !prev.isComplete, s.start - prev.end < 0.6 { c += 0.6 } // would begin mid-sentence
        return c
    }

    /// Exact cut points: a breath before the first word, and room for the laugh after the last.
    func cutPoints(_ r: ClosedRange<Int>, _ s: [Sentence], _ sig: Signals, duration: Double, banners: [ScreenText] = []) -> (Double, Double) {
        let a = s[r.lowerBound].start, b = s[r.upperBound].end
        let before = r.lowerBound > 0 ? a - s[r.lowerBound - 1].end : a
        let next = r.upperBound + 1 < s.count ? s[r.upperBound + 1].start : duration
        var end = b + min(0.35, max(0, next - b) * 0.8)
        if let e = sig.events(b, b + 1.5).first(where: { [.laughter, .applause, .cheering, .gasp].contains($0.kind) }) { end = max(end, min(e.end, b + 3, next - 0.05)) }
        // A result that appears just after the last word is the ending.
        if let t = banners.first(where: { Timeline.isResult($0.text) && $0.start > b - 1.5 && $0.start < b + 4 }) { end = max(end, min(t.start + 2.2, next - 0.05)) }
        return (max(0, a - min(0.15, max(0, before) * 0.5)), min(end, duration))
    }

    /// Things happen without anyone talking: a race, a fight, a jump. When wordless footage with something going on
    /// leads into a clip, the clip begins there, so the viewer sees the event and not only the reaction to it.
    func actionStart(_ a: Double, _ b: Double, _ r: ClosedRange<Int>, _ s: [Sentence], _ line: Timeline, story: ClosedRange<Int>?, floor: Double? = nil) -> Double {
        let quietFrom = max(r.lowerBound > 0 ? s[r.lowerBound - 1].end + 0.3 : 0, floor ?? 0)
        let partial = story.map { $0.lowerBound < r.lowerBound } ?? false
        let want = partial ? preferences.flexMaximum * 0.85 : preferences.target
        guard a - quietFrom > 5, want - (b - a) > 4 else { return a }
        let from = max(quietFrom, b - want), told = line.banners.contains { $0.start < a && $0.end > from } || !line.sight.scenes(from, a).isEmpty || line.signals.events(from, a).contains { $0.kind != .music }
        // "FIGHT!" or "GO" on screen says exactly when it began, and the whole bout is worth a longer clip.
        if let t = line.banners.last(where: { $0.start >= quietFrom && $0.start < a - 4 && b - $0.start <= preferences.flexMaximum && !Set(Timeline.words($0.text)).isDisjoint(with: ["fight", "go", "start", "begin"]) }) { return max(quietFrom, t.start - 1) }
        return told ? from : a
    }

    // MARK: Scoring

    func salience(_ s: Sentence, _ sig: Signals) -> Double {
        let words = s.words.map(\.bare)
        // Loudness only supports a moment. On its own, or under gunfire, it says little.
        let near = sig.events(s.start, s.end + 1.5), people = near.contains { SoundEvent.human.contains($0.kind) }, noisy = near.contains { $0.kind == .action || $0.kind == .music }
        var v = min(2.5, max(0, sig.peak(s.start, s.end))) * (noisy && !people ? 0.15 : 0.45)
        let said = s.text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        v += min(2.4, Self.outbursts.reduce(0) { $0 + (said.contains($1.0) ? $1.1 : 0) })
        v += Double(words.filter(Self.striking.contains).count) * 0.5
        if s.text.contains("?") { v += 0.3 }
        if s.text.contains("!") { v += 0.4 }
        for e in near { v += [.laughter: 1.6, .gasp: 1.2, .cheering: 1.2, .applause: 1.0, .shout: 1.2, .crying: 1.2, .booing: 0.8, .action: 0.1][e.kind, default: 0] }
        return v
    }

    func score(_ r: ClosedRange<Int>, _ s: [Sentence], _ sig: Signals, _ m: Moment?, story: Story? = nil, line: Timeline? = nil, focus: ContentFocus = .conversation) -> (scores: Scores, reasons: [String], concerns: [String]) {
        let range = Array(s[r]), a = range[0].start, b = range.last!.end
        var out = Scores(), why: [String] = [], bad: [String] = []
        func pct(_ x: Double) -> Double { min(100, max(0, x)) }
        /// Judgement leads, measured signals adjust it.
        func blend(_ rating: Double?, _ signal: Double) -> Double { pct(rating.map { ($0 - 1) / 9 * 92 * 0.65 + signal * 0.35 } ?? signal) }

        let sal = range.map { salience($0, sig) }, opening = range[0], openPenalty = openingPenalty(opening, after: r.lowerBound > 0 ? s[r.lowerBound - 1] : nil)
        let midSentence = r.lowerBound > 0 && !s[r.lowerBound - 1].isComplete && opening.start - s[r.lowerBound - 1].end < 0.6
        let banners = line?.banners.filter { $0.start < b + 2 && $0.end > a } ?? [], result = banners.first { Timeline.isResult($0.text) }
        let events = sig.events(a, b + 1.5), peak = sig.peak(a, b), words = range.flatMap(\.words)
        let counts = Dictionary(grouping: events, by: \.kind).mapValues(\.count)
        let crowd = events.filter { SoundEvent.human.contains($0.kind) }, late = a + (b - a) * 0.55
        let shown = story.map { !$0.ending.lowercased().contains("not shown") && !$0.ending.isEmpty } ?? true
        let lands = result != nil || crowd.contains { $0.end > late } || (shown && (m?.payoff ?? 5) >= (focus == .conversation ? 5 : 6))

        out.hook = pct(blend(m?.hook, pct(35 + sal[0] * 25 + (opening.text.contains("?") ? 12 : 0))) - openPenalty * 20)
        out.engagement = blend(m?.interest, pct(25 + sal.reduce(0, +) / Double(sal.count) * 45))
        out.emotion = blend(m?.fun, pct(20 + max(0, peak) * 18 + Double(counts[.laughter, default: 0]) * 14 + Double(counts[.gasp, default: 0] + counts[.shout, default: 0]) * 14 + Double(counts[.cheering, default: 0] + counts[.applause, default: 0]) * 10))

        // Setup counts as present when the clip begins where its part of the recording begins, or when enough is said and shown.
        let opens = line.map { $0.act(around: r).lowerBound == r.lowerBound } ?? false, named = banners.contains { $0.size >= 0.1 && !Timeline.isResult($0.text) }
        let clean = pct(45 + (opens ? 15 : 0) + (named ? 12 : 0) + min(25, Double(words.count) / 4) - openPenalty * 50 - (range.last!.isComplete ? 0 : 15))
        out.context = blend(m?.context, clean); out.standalone = blend(m?.standalone, clean)
        out.coherence = blend(m?.coherence, pct(clean - (words.count < 25 ? 25 : 0) + (lands ? 15 : 0)))
        out.payoff = blend(m?.payoff, pct(20 + (result != nil ? 35 : 0) + min(45, (sal.suffix(max(1, sal.count / 3)).max() ?? 0) * 18)))
        out.clarity = pct(blend(m.map { ($0.context + $0.coherence) / 2 }, clean) + [-35, 0, 10][min(2, max(0, story?.clear ?? 1))])
        out.lens = focus; out.genre = genre.kind == .conversation ? nil : genre.kind; out.insight = blend(m?.insight, out.engagement); out.originality = blend(m?.fresh, pct(25 + (sal.max() ?? 0) * 18))
        out.surprise = blend(m?.surprise, pct(25 + (sal.max() ?? 0) * 18)); out.impact = blend(m?.feeling, out.emotion)
        let fits = story.map { focus == .gaming ? MomentKind.gaming.contains($0.kind) : focus == .streamer ? MomentKind.streamer.contains($0.kind) : $0.kind != .nothing } ?? true
        out.relevance = blend(m?.relevance, fits ? 75 : 35)
        // Pacing: time in which nobody speaks and nothing is heard. Captions: words need time to be read.
        let gaps = zip(range, range.dropFirst()).map { max(0, $1.start - $0.end - 0.8) }, dead = zip(gaps, range).filter { g, x in g > 0.4 && sig.events(x.end, x.end + g + 0.8).isEmpty }.map(\.0).reduce(0, +)
        out.pacing = pct(100 - dead / max(1, b - a) * 220); let rate = Double(words.count) / max(1, b - a - dead)
        out.captions = pct(100 - max(0, rate - 3.6) * 28)
        out.shareability = blend(m?.share, (out.engagement + out.emotion) / 2)

        // What an editor would send back.
        if midSentence { out.context = min(out.context, 45); out.standalone = min(out.standalone, 45); bad.append("Starts in the middle of a sentence") }
        else if openPenalty > 0.3 { bad.append("The first words lean on something said earlier") }
        if !range.last!.isComplete, result == nil { out.payoff = min(out.payoff, 50); bad.append("The last sentence is cut short") }
        if !lands { out.payoff = min(out.payoff, 40); out.coherence = min(out.coherence, 60); bad.append("No clear payoff") }
        if let m, m.context <= 3 { out.standalone = min(out.standalone, 40); bad.append("A stranger may not know what is going on") }
        // What nobody could make out explains nothing to a viewer either.
        let clear = range.filter(\.isClear).reduce(0) { $0 + $1.words.count }, seen = line.map { !$0.sight.scenes(a, b).isEmpty } ?? false
        if clear < 12, clear < words.count / 2, !seen, result == nil { for k in [\Scores.context, \.coherence, \.standalone, \.payoff] { out[keyPath: k] = min(out[keyPath: k], 42) }; bad.append("Most of what is said cannot be made out") }
        if words.count < 25, banners.isEmpty { out.coherence = min(out.coherence, 40); bad.append("Little is said or shown that explains the moment") }

        if dead > 5 { bad.append("About \(Int(dead)) seconds pass in silence") }
        if rate > 5 { bad.append("The speech is fast, so the captions change quickly") }
        if let story, !crowd.isEmpty, story.cause.isEmpty || story.cause.lowercased().contains("not shown") || story.cause.lowercased().contains("unclear") { out.context = min(out.context, 45); bad.append("People react, but the clip does not show why") }
        if story?.clear == 0 || story?.kind == .nothing { for k in [\Scores.context, \.coherence, \.standalone, \.payoff, \.insight] { out[keyPath: k] = min(out[keyPath: k], 38) }; bad.append("It is not clear what happens here") }

        let conf = words.reduce(0) { $0 + $1.confidence } / Double(max(1, words.count))
        let level = sig.levels(a, b).map(Double.init).sorted(), speech = level.isEmpty ? -90 : level[level.count * 3 / 4]
        out.audio = pct(conf * 70 + min(30, max(0, speech - sig.noiseFloor))) // recogniser confidence plus separation from background noise
        if conf < 0.55 { bad.append("Some speech was hard to make out, so check the captions") }
        out.visual = 60 // replaced once frames are examined

        if let result { why.append("The result appears on screen: \(result.text)") }
        if let n = counts[.laughter] { why.append(n > 1 ? "Laughter \(n) times" : "Laughter in the clip") }
        if counts[.gasp] != nil { why.append("Audible gasp") }
        if counts[.cheering] != nil || counts[.applause] != nil { why.append("Crowd reaction") }
        if counts[.shout] != nil { why.append("Raised voices") }
        if peak > 1.8 { why.append("Louder than usual for this recording") }
        if opening.text.contains("?") { why.append("Opens with a question") }
        if m == nil, why.isEmpty { why.append("Strong wording: \u{201C}\(range.max { salience($0, sig) < salience($1, sig) }!.text.prefix(80))\u{201D}") }
        return (out, why, bad)
    }

    /// The sentence shown under "Why this clip": the model's view of the appeal, then what is actually there.
    static func explanation(_ story: Story?, _ sc: Scores, concerns: [String], fallback: [String]) -> String {
        guard let story, !story.isEmpty else { return (fallback.first ?? "A strong moment in the recording") + "." }
        func full(_ t: String) -> String { let t = t.trimmingCharacters(in: .whitespaces); return t.isEmpty || ".!?…".contains(t.last!) ? t : t + "." }
        let parts = [(sc.context >= 55, "setup"), (sc.engagement >= 40, "event"), (sc.payoff >= 55, "payoff")].filter(\.0).map(\.1)
        let shape = parts.count == 3 ? "The clip has a clear setup, event and payoff." : parts.contains("payoff") ? "The payoff is clear, but the setup is thin." : parts.contains("setup") ? "The situation is clear, but the ending is mild." : "It works better as a short reaction than as a full story."
        return [full(story.appeal), shape].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Words a game shows between two rounds.
    static func closes(_ t: String) -> Bool { let w = Timeline.words(t).joined(separator: " "); return ["switching sides", "next round", "intermission", "loading next", "match starting", "match begins", "next match", "returning to lobby"].contains { w.contains($0) } }
    static func category(_ sig: [SoundEvent], _ text: String) -> Category {
        if sig.contains(where: { $0.kind == .laughter }) { return .funny }
        if sig.contains(where: { SoundEvent.human.contains($0.kind) }) { return .reaction }
        return text.contains("?") ? .interesting : .storytelling
    }

    // MARK: Search

    /// Reading windows of about 420 words, sharing their edges so no moment is split between two.
    static func windows(_ s: [Sentence], words limit: Int = 420, overlap: Int = 90) -> [Range<Int>] {
        var out: [Range<Int>] = [], i = 0
        while i < s.count {
            var j = i, n = 0
            while j < s.count, n + s[j].words.count <= limit || j == i { n += s[j].words.count; j += 1 }
            out.append(i..<j)
            if j >= s.count { break }
            var back = j, m = 0
            while back > i + 1, m < overlap { back -= 1; m += s[back].words.count }
            i = back
        }
        return out
    }

    public func find(_ t: Transcript, _ sig: Signals, duration: Double, recording: String = "", channel: String? = nil, chapters: [Chapter] = [], sight: Sight = Sight(), look: (@Sendable ([ClosedRange<Double>]) async throws -> [SceneNote])? = nil, excluding: [ClosedRange<Double>] = [], breaks: (@Sendable (Double, Double) async throws -> [ClosedRange<Double>])? = nil, progress: (@Sendable (Double) -> Void)? = nil) async throws -> Outcome {
        var focus = Self.focus(preferences.focus, recording: recording, text: t.words.map(\.text).joined(separator: " "), sig), kind = Genre()
        // Games and streams are known from their words and sounds. For the rest the model says what it is.
        if preferences.focus == .automatic, focus == .conversation, preferences.useLanguageModel, let model, model.unavailableReason == nil {
            do { if let g = try await model.genre(of: Genre.sample(t.sentences()), recording: recording) { kind = g; focus = g.kind.focus } } catch let e where e is CancellationError || e is ModelAway { throw e } catch { log("highlights: kind of recording not judged: \(error)") }
        }
        // A recording named only by its date says nothing, and people often talk about other things while they play.
        if preferences.focus == .automatic, focus == .conversation, Self.showsGame(sight.texts.map(\.text), about: kind.about) { focus = .gaming; kind = Genre() }
        log("highlights: treated as \(focus.rawValue), \(kind.kind.rawValue)\(kind.about.isEmpty ? "" : " (\(kind.about))")")
        var me = self; me.genre = kind
        if preferences.automatic { me.preferences.count = HighlightPreferences.most(duration) }
        if focus == .conversation {
            me.preferences.stretch = 2
            // A thought needs the time it needs. The usual target is made for reactions and cut explanations off halfway.
            if preferences.automatic, preferences.target == HighlightPreferences().target { me.preferences.target = 60; me.preferences.maximum = max(120, preferences.maximum) }
        }
        return try await me.search(t, sig, duration: duration, recording: recording, channel: channel, chapters: chapters, focus: focus, sight: sight, look: look, excluding: excluding, breaks: breaks, progress: progress)
    }

    /// Keeps what was read of a long recording, so stopping halfway loses nothing.
    public struct Memo: Sendable { var load: @Sendable () -> [String: [Moment]]?; var save: @Sendable ([String: [Moment]]) throws -> Void }
    public var memo: Memo?
    var genre = Genre()
    /// Who speaks when, where that is known.
    public var turns: [Turn] = []
    /// Told about each clip as soon as it has passed every check, before the search is over.
    public var found: (@Sendable (Candidate) async -> Void)?
    /// What the search is doing at this moment, for the person waiting, and how far it is.
    public var doing: (@Sendable (String, Double) -> Void)?
    /// What people who already watched it did.
    public var audience = Audience()
    /// Moments the person asked for. Only these are fitted and described, and none is turned down.
    var wanted: [ClosedRange<Double>]?
    private static func shared(_ w: ClosedRange<Double>, _ c: Candidate) -> Double { min(w.upperBound, c.end) - max(w.lowerBound, c.start) }
    /// "Clip that" is said after something worth clipping, so the moment is what came before.
    static func asksForClip(_ t: String) -> Bool { plain(t).range(of: #"\b(clip (that|this|it)( up| chat| please| bro)?|(somebody|someone|chat) clip)\b"#, options: .regularExpression) != nil }

    func search(_ t: Transcript, _ sig: Signals, duration: Double, recording: String = "", channel: String? = nil, chapters: [Chapter] = [], focus: ContentFocus, sight: Sight = Sight(), look: (@Sendable ([ClosedRange<Double>]) async throws -> [SceneNote])? = nil, excluding: [ClosedRange<Double>] = [], breaks: (@Sendable (Double, Double) async throws -> [ClosedRange<Double>])? = nil, progress: (@Sendable (Double) -> Void)? = nil) async throws -> Outcome {
        var t = t; if !turns.isEmpty { t.words = Voices.mark(t.words, turns) }
        let s = t.sentences()
        guard !s.isEmpty else { throw PulsoError("No speech was found, so there is nothing to choose clips from yet.") }
        var moments: [(ClosedRange<Int>, Moment?)] = [], notes: [String] = []
        var line = Timeline(sentences: s, signals: sig, sight: sight, recording: recording); line.channel = channel; line.chapters = chapters
        let topics = Topics(s), talk = focus == .conversation
        // Adverts, and an opening cut together from later moments, are not worth reading or clipping.
        var excluding = excluding + chapters.filter { $0.end > $0.start && ($0.isAdvert || $0.isTeaser && duration > 1200 && $0.start < 5 && $0.end < 300) }.map { $0.start...$0.end }
        if let e = Topics.teaserEnd(s, duration: duration) { excluding.append(0...e) }
        let able = preferences.useLanguageModel && model?.unavailableReason == nil ? model : nil
        doing?("Detecting advertisements", 0.02)
        let adverts = wanted == nil ? try await Adverts.find(s, screen: sight.texts, duration: duration, promotes: able.map { m in { try await m.promotes($0) } }) : []
        excluding += adverts.map(\.range)
        for x in adverts { log("adverts: \(clock(x.start)) to \(clock(x.end)) \(x.kind.rawValue) \(x.sure ? "" : "not sure ")\(x.signs)") }
        let sold = adverts.filter { $0.kind == .sponsor && $0.sure }, doubt = adverts.filter { !$0.sure }
        if !sold.isEmpty { notes.append("Left out \(sold.count == 1 ? "an advertisement" : "\(sold.count) advertisement breaks"): \(sold.map { "\(clock($0.start)) to \(clock($0.end))" }.joined(separator: ", ")).") }
        for x in doubt { notes.append("\(clock(x.start)) to \(clock(x.end)) may be an advertisement, so it was not used. Have a look at it if you want a clip from there.") }
        if talk, wanted == nil, let able, var found = try await interview(s, sig, line: line, walls: excluding, duration: duration, recording: recording, model: able, found: self.found, progress: progress) {
            found = Array(found.prefix(preferences.count))
            if found.isEmpty { notes.append("No question in this recording has an answer that works as a clip on its own.") } else if found.count < preferences.count { notes.append("Found \(found.count) \(found.count == 1 ? "question" : "questions") with a complete answer. The rest would not make sense on their own.") }
            var o = Outcome(candidates: found, notes: notes, focus: focus); o.genre = genre; o.genre?.kind = .conversation; o.adverts = adverts; progress?(1); return o
        }
        for x in excluding { log("highlights: left out \(clock(x.lowerBound)) to \(clock(x.upperBound))") }
        func barred(_ a: Double, _ b: Double) -> Bool { excluding.contains { min($0.upperBound, b) - max($0.lowerBound, a) > 1 } }

        if let wanted { moments = wanted.compactMap { w in let i = s.indices.filter { s[$0].end > w.lowerBound && s[$0].start < w.upperBound }; return i.isEmpty ? nil : (i.first!...i.last!, nil) } }
        else if let model, preferences.useLanguageModel {
            if let reason = model.unavailableReason { notes.append("Chosen from audio and wording only. \(reason)") }
            else {
                let w = talk ? Self.windows(s, words: 750, overlap: 120) : Self.windows(s); var skipped = 0, done = memo?.load() ?? [:]
                for (k, r) in w.enumerated() {
                    try Task.checkCancellation()
                    if excluding.contains(where: { $0.lowerBound <= s[r.lowerBound].start + 1 && $0.upperBound >= s[r.upperBound - 1].end - 1 }) { continue }
                    let cues = Dictionary(uniqueKeysWithValues: r.compactMap { i -> (Int, String)? in
                        let e = sig.events(s[i].start, s[i].end + 1).filter { $0.kind != .music }, until = i + 1 < s.count ? s[i + 1].start : s[i].end + 4
                        let shown = line.banners.filter { $0.start >= s[i].start && $0.start < until }.prefix(2).map { "on screen: \($0.text)" }
                        let all = Set(e.map(\.kind.rawValue)).sorted() + shown
                        return all.isEmpty ? nil : (i, all.joined(separator: ", "))
                    })
                    // The model sometimes refuses a whole passage over one line. Reading it in halves loses only the part it will not read.
                    func read(_ r: Range<Int>, _ depth: Int) async throws {
                        let key = "\(r.lowerBound)-\(r.upperBound)"
                        if let m = done[key] { moments += m.map { ($0.first...$0.last, $0) }; return }
                        do {
                            let m = try await model.moments(in: Array(s[r]), offset: r.lowerBound, cues: cues, recording: recording + genre.note, focus: focus)
                            moments += m.map { ($0.first...$0.last, $0) }; done[key] = m; try? memo?.save(done)
                        }
                        catch let e where e is CancellationError || e is ModelAway { throw e }
                        catch {
                            guard depth > 0, r.count >= 8 else { skipped += 1; log("highlights: \(clock(s[r.lowerBound].start)) to \(clock(s[r.upperBound - 1].end)) could not be read: \(error.localizedDescription)"); return }
                            let mid = r.lowerBound + r.count / 2
                            try await read(r.lowerBound..<min(r.upperBound, mid + 2), depth - 1); try await read(mid..<r.upperBound, depth - 1)
                        }
                    }
                    try await read(r, 2)
                    progress?(Double(k + 1) / Double(w.count) * 0.5)
                }
                if skipped > 0 { notes.append("The language model would not read \(skipped) short \(skipped == 1 ? "passage" : "passages"). Those used audio and wording only.") }
            }
        }
        if talk { moments = Self.evened(moments) }
        // In a conversation a laugh or a raised voice says little about what was worth hearing, so once the words have been read
        // the sound only speaks for passages that could not be.
        let heard = moments.map(\.0), readWell = talk && moments.count >= max(4, preferences.count)
        let peaks = audience.peaks(duration: duration)
        // Signal peaks catch reactions the words alone do not show, and carry the whole job without a model.
        let ranked = s.indices.map { ($0, salience(s[$0], sig)) }.filter { $0.1 > 0.25 }.sorted { $0.1 > $1.1 }
        // A reaction is worth nothing without its cause, so a reaction brings the lines just before it.
        if wanted == nil { moments += ranked.filter { i, _ in !readWell || !heard.contains { $0.lowerBound - 60 <= i && i <= $0.upperBound + 60 } }.prefix(readWell ? 2 : preferences.count * 4).map { i, _ in
            var a = i; let floor = line.act(around: i...i).lowerBound
            if sig.events(s[i].start - 0.5, s[i].end + 1.5).contains(where: { SoundEvent.human.contains($0.kind) }) { while a > floor, i - a < 4, s[i].start - s[a - 1].start < 14 { a -= 1 } }
            return (a...i, nil)
        } }
        // A result on screen marks the end of something that was worth following.
        let results = line.banners.filter { Timeline.isResult($0.text) }
        let endings: [ClosedRange<Int>] = wanted != nil ? [] : results.compactMap { t in
            let near = s.indices.filter { s[$0].end > t.start - 10 && s[$0].start < t.start + 4 }
            return near.isEmpty ? nil : near.first!...near.last!
        } + (wanted != nil ? [] : line.gameEvents().filter { $0.weight >= 0.6 }.sorted { $0.weight > $1.weight }.prefix(preferences.count * 3).compactMap { e in
            // What led to it is in the lines just before.
            let near = s.indices.filter { s[$0].end > e.time - 12 && s[$0].start < e.time + 4 }
            return near.isEmpty ? nil : near.first!...near.last!
        })
        if moments.isEmpty { moments = stride(from: 0, to: s.count, by: max(1, s.count / (preferences.count * 2))).map { ($0...$0, nil) } }

        /// A proposal with everything needed to fit and score it again.
        struct Draft { var core: ClosedRange<Int>; var range: ClosedRange<Int>; var moment: Moment?; var story: ClosedRange<Int>?; var limits: ClosedRange<Int>?; var told: Story?; var studied = false; var checked = false; var candidate: Candidate }
        func draft(_ core: ClosedRange<Int>, _ m: Moment?, _ by: String, story: ClosedRange<Int>? = nil, _ limits: ClosedRange<Int>? = nil, told: Story? = nil) -> Draft? {
            guard let core = Self.withoutAdvert(core, s) else { return nil }
            // An advert or a goodbye after the moment ends the clip, whatever length was asked for.
            let stop = Self.beforeAdvert(core, s), all = limits ?? 0...(s.count - 1)
            guard let r = fit(core, s, story: story, within: stop < all.upperBound ? all.lowerBound...max(core.upperBound, stop) : limits) else { return nil }
            var (a, b) = cutPoints(r, s, sig, duration: duration, banners: line.banners)
            a = actionStart(a, b, r, s, line, story: story, floor: limits.map { s[$0.lowerBound].start })
            var text = s[r].map(\.text).joined(separator: " ")
            if focus == .conversation {
                if Self.farewell(s[r].map(\.text)) { return nil }
                // "The thing about it is, is that..." is often split in two, which leaves the clip starting on the hinge.
                let n = Self.hinge(s[r.lowerBound].text); if n > 0, s[r.lowerBound].words.count > n + 3 { a = max(a, s[r.lowerBound].words[n].start - 0.06); text = text.split(separator: " ").dropFirst(n).joined(separator: " ") }
            }
            var (sc, why, bad) = score(r, s, sig, m, story: told, line: line, focus: focus); let cat = m?.category ?? Self.category(sig.events(a, b), text)
            if preferences.avoid.contains(cat) || barred(a, b) { return nil }
            if !audience.isEmpty {
                let (v, said) = audience.lift(a, b, duration: duration, peaks: peaks)
                if v > 0 { sc.engagement = min(100, sc.engagement + 6 + 12 * v); sc.shareability = min(100, sc.shareability + 6 + 12 * v); sc.hook = min(100, sc.hook + 5 * v); why += said }
            }
            if (r.lowerBound...min(s.count - 1, r.upperBound + 2)).contains(where: { Self.asksForClip(s[$0].text) && s[$0].start < b + 10 }) { sc.engagement = min(100, sc.engagement + 10); sc.shareability = min(100, sc.shareability + 12); why.append("Someone asked for this to be clipped") }
            return Draft(core: core, range: r, moment: m, story: story, limits: limits, told: told, candidate: Candidate(id: String(format: "%06d-%06d", Int(a * 10), Int(b * 10)), start: a, end: b, category: cat, scores: sc, reasons: why, concerns: bad, story: told, part: line.openings().isEmpty ? nil : s[line.act(around: core).lowerBound].start, explanation: Self.explanation(told, sc, concerns: bad, fallback: [m?.why ?? ""].filter { !$0.isEmpty } + why), excerpt: s[r].allSatisfy(\.isClear) ? text : s[r].filter(\.isClear).map(\.text).joined(separator: " "), proposedBy: by, metadata: ClipMetadata()))
        }
        let proposed = join(moments.filter { $0.1 != nil }.map { ($0.0, $0.1!) }, s)
        var pool = proposed.compactMap { draft($0.0, $0.1, model!.name, story: $0.0) } + moments.filter { $0.1 == nil }.compactMap { draft($0.0, nil, "signals") } + endings.compactMap { draft($0, nil, "screen", story: line.act(around: $0)) }
        if wanted == nil {
            // The lines before a time, back to where the moment could have begun.
            func before(_ t: Double, _ span: Double) -> ClosedRange<Int>? { let i = s.indices.filter { s[$0].end > t - span && s[$0].end <= t + 1 }; return i.isEmpty ? nil : i.first!...i.last! }
            for i in s.indices where Self.asksForClip(s[i].text) { if let r = before(s[i].start, 22), let d = draft(r.lowerBound...i, nil, "asked") { pool.append(d); log("asked for a clip at \(clock(s[i].start)): \(s[i].text.prefix(80))") } }
            for p in peaks.prefix(max(6, preferences.count * 2)) {
                // Chat answers late. A step of the replay graph marks where people jump to, so the moment is in it. In a long video a step is long, and the liveliest line in it leads.
                let r: ClosedRange<Int>?
                if p.fromChat { r = before(p.start + 3, 22) } else {
                    let i = s.indices.filter { s[$0].end > p.start && s[$0].start < p.end }
                    if p.end - p.start <= 25 || i.count < 3 { r = i.isEmpty ? nil : i.first!...i.last! }
                    else { let k = i.max { salience(s[$0], sig) < salience(s[$1], sig) }!; r = before(s[k].end, 18).map { max(i.first!, $0.lowerBound)...k } }
                }
                if let r, let d = draft(r, nil, "viewers") { pool.append(d) }
            }
            if !peaks.isEmpty { log("viewers: \(peaks.count) peaks, first \(peaks.prefix(6).map { "\(clock($0.start)) \($0.fromChat ? "chat" : "replay") \(Int($0.strength * 100))" })") }
        }
        if pool.isEmpty { throw PulsoError("No moment fits between \(Int(preferences.flexMinimum)) and \(Int(preferences.flexMaximum)) seconds. Try a shorter target length.") }

        var rejected = 0
        /// Works out the story of one proposal, refits it to that story, and rates the result.
        func study(_ id: String) async throws {
            try Task.checkCancellation()
            guard let model, let i = pool.firstIndex(where: { $0.candidate.id == id && !$0.studied }) else { return }
            pool[i].studied = true
            let d = pool[i]
            do {
                let act = line.act(around: d.core)
                // A win or defeat is only a story with the attempt in it, so the clip reaches back to where the attempt began.
                let won = line.banners.first { Timeline.isResult($0.text) && $0.start < min(s[d.core.upperBound].end + 12, s[act.upperBound].end + 4) && $0.end > s[d.core.lowerBound].start }
                let whole = won.flatMap { self.attempt($0.start, d.core, act, s) }
                let attempt = whole?.lowerBound, held = whole.map { min(d.core.lowerBound, $0.upperBound)...$0.upperBound } ?? d.core
                let closing = Self.beforeOutro(d.core.lowerBound...max(d.core.upperBound, act.upperBound), s)
                let core0 = min(attempt ?? held.lowerBound, held.lowerBound)...max(held.lowerBound, min(held.upperBound, closing))
                let near = try await extent(core0, s, model)
                // When a result is shown, everything since the challenge began is part of the story.
                let last = max(core0.upperBound, min(act.upperBound, near.upperBound, closing))
                let story = won != nil ? min(act.lowerBound, core0.lowerBound)...last : min(core0.lowerBound, max(near.lowerBound, act.lowerBound))...last
                let arc = talk && won == nil && wanted == nil ? try await self.arc(core0, near, s, model) : nil
                guard let f = arc.map({ draft($0, d.moment, d.candidate.proposedBy, story: $0, $0) }) ?? draft(core0, d.moment, d.candidate.proposedBy, story: story) else { return }
                let (a, b) = (f.candidate.start, f.candidate.end)
                func read(_ text: String, _ facts: [String]) async throws -> (Story, Moment) {
                    var told = try await model.story(in: text, facts: facts, recording: recording)
                    for k in [\Story.who, \.setup, \.event, \.ending, \.cause, \.appeal] { told[keyPath: k] = MetadataWriter.naming(told[keyPath: k], line.hero) }
                    // A result the screen or the speech contradicts is taken out before anything is built on it.
                    let o = line.facts(a, b).outcome
                    for k in [\Story.event, \.ending, \.appeal] { let t = told[keyPath: k], h = MetadataWriter.honest(t, told, o); if h != t { log("story: \(id) dropped \u{201C}\(t)\u{201D}"); told[keyPath: k] = h } }
                    let sure = MetadataWriter.solid(text, facts) + " " + recording, said = text.split(separator: "\n").filter { $0.contains(" SAID") }.joined(separator: " ")
                    for k in [\Story.setup, \.event, \.ending, \.cause, \.appeal] { let t = told[keyPath: k], calm = MetadataWriter.sober(t, sure), h = k == \Story.setup ? calm : MetadataWriter.measured(calm, said); // a setup may state a goal, such as "has to jump farther"
                        if h != t { log("story: \(id) changed \u{201C}\(t)\u{201D} to \u{201C}\(h)\u{201D}"); told[keyPath: k] = h } }
                    if told.event.isEmpty { told.event = told.setup }
                    if told.kind == .win, o.lost, !o.won { told.kind = .loss } else if told.kind == .loss, o.won, !o.lost { told.kind = .win }
                    return (told, try await model.judge(told, timeline: text, recording: recording, focus: focus))
                }
                var told: Story, m: Moment
                do { (told, m) = try await read(line.text(a, b), line.before(a) + line.facts(a, b).lines) }
                catch let e where e is CancellationError || e is ModelAway { throw e }
                catch { log("highlights: \(id) read again without scene descriptions: \(error)"); (told, m) = try await read(line.text(a, b, seen: false), line.facts(a, b).lines) }
                // With the story known, small talk in front of it is easy to recognise.
                var span = story; var core = core0; let opening = Array(f.range.prefix(min(10, f.range.count / 2)))
                if let arc { core = arc; span = arc } else if !opening.isEmpty {
                    let keep = try await model.needed(opening.map { s[$0].text }, for: told), begun = max(zip(opening, keep).first { $0.1 }?.0 ?? f.range.lowerBound, Self.afterHousekeeping(f.range, s)), first = attempt.map { min(begun, max($0, f.range.lowerBound)) } ?? begun
                    if first > f.range.lowerBound, first <= core0.upperBound, let g = draft(max(first, core0.lowerBound)...core0.upperBound, m, d.candidate.proposedBy, story: first...max(first, story.upperBound), told: told), g.range.lowerBound > f.range.lowerBound {
                        core = max(first, core0.lowerBound)...core0.upperBound; span = first...max(first, story.upperBound)
                        (told, m) = try await read(line.text(g.candidate.start, g.candidate.end, seen: false), line.before(g.candidate.start) + line.facts(g.candidate.start, g.candidate.end).lines)
                    }
                }
                if var n = draft(core, m, d.candidate.proposedBy, story: span, arc ?? d.limits, told: told) { n.studied = true; pool.remove(at: i); pool.append(n) }
            } catch let e where e is CancellationError || e is ModelAway { throw e } catch { log("highlights: \(id) not judged: \(error)") }
        }

        // First proposals are rough. The model takes a closer look at the leading ones: how far each story
        // reaches in both directions, then how good the resulting clip is, all rated on the same terms.
        if let model, preferences.useLanguageModel, model.unavailableReason == nil {
            let leading = Self.select(pool.map(\.candidate), count: talk ? preferences.count * 2 : preferences.count + max(3, preferences.count / 2), duration: duration, target: preferences.target, topics: talk ? topics : nil)
            // Watch the footage around them before deciding what each one is about.
            // For talk the footage is people sitting and speaking, so describing it costs minutes and says nothing.
            if let look, !talk { line = Timeline(sentences: s, signals: sig, sight: Sight(texts: sight.texts, scenes: try await look(leading.map { max(0, $0.start - 12)...min(duration, $0.end + 8) })), recording: recording); line.channel = channel; line.chapters = chapters }
            progress?(0.8)
            for (k, c) in leading.enumerated() {
                try await study(c.id)
                progress?(0.8 + 0.15 * Double(k + 1) / Double(leading.count))
            }
            // Fitting changes what overlaps what, so a moment nobody has studied yet can move up. Study it before trusting it.
            for _ in 0..<preferences.count {
                guard let c = Self.select(pool.map(\.candidate), count: preferences.count, duration: duration, target: preferences.target, topics: talk ? topics : nil).first(where: { p in pool.contains { $0.candidate.id == p.id && $0.told == nil && !$0.studied } }) else { break }
                try await study(c.id)
            }
            // Quality gate. A moment the model cannot explain, or that scores poorly as a story, is turned down rather than used to fill the count.
            for i in pool.indices where pool[i].told == nil { pool[i].candidate.scores.context *= 0.75; pool[i].candidate.scores.standalone *= 0.75 }
            // One the model never explained is only used when nothing explained is good enough.
            if wanted == nil {
            let explained = pool.contains { $0.told != nil && $0.candidate.scores.overall >= Self.gate(focus) }
            let kept = pool.filter { $0.told == nil ? !explained && $0.candidate.scores.overall >= 62 : $0.candidate.scores.overall >= Self.gate(focus) }
            for d in pool where d.told == nil && explained { log("gate: left out \(d.candidate.id), never explained") }
            let turned = pool.filter { d in d.told != nil && d.candidate.scores.overall < Self.gate(focus) && !kept.contains { Self.overlap($0.candidate.start...$0.candidate.end, d.candidate.start...d.candidate.end) > 0.2 } }
            for d in turned { log("gate: turned down \(d.candidate.id) \(Int(d.candidate.scores.overall)) \(d.told?.kind.rawValue ?? "") \(d.candidate.concerns)") }
            pool = kept; rejected = Self.select(turned.map(\.candidate), count: 99, duration: duration, target: preferences.target, topics: talk ? topics : nil).count
            }
        }

        if let wanted {
            // In the order they fit the description, each moment once.
            var out: [Candidate] = []
            for w in wanted { if let d = pool.filter({ d in !out.contains { Self.overlap($0.start...$0.end, d.candidate.start...d.candidate.end) > 0.2 } }).max(by: { Self.shared(w, $0.candidate) < Self.shared(w, $1.candidate) }), Self.shared(w, d.candidate) > 1 { out.append(d.candidate) } }
            return Outcome(candidates: out, notes: notes, focus: focus)
        }
        // A fade to black separates two parts of an edited video, and a clip should not cross it.
        var picked = Self.select(pool.map(\.candidate), count: preferences.count, duration: duration, target: preferences.target, topics: talk ? topics : nil)
        if let breaks {
            while let c = picked.first(where: { p in pool.contains { $0.candidate.id == p.id && !$0.checked } }) {
                let i = pool.firstIndex { $0.candidate.id == c.id && !$0.checked }!, d = pool[i]
                let found = try await breaks(max(0, c.start - 0.4), min(duration, c.end + 0.6))
                pool[i].checked = true
                // Black at either end, such as a fade while people are still laughing, is simply trimmed.
                let words = s[d.range.lowerBound].start...s[d.range.upperBound].end
                for b in found {
                    if b.lowerBound >= words.upperBound - 0.4 { pool[i].candidate.end = min(pool[i].candidate.end, b.lowerBound - 0.05) } // not even one black frame may be the last
                    // Speech carries on over the black, as after dying in a game, so the clip goes on until the picture is back.
                    if b.lowerBound < words.upperBound - 0.4, b.upperBound > pool[i].candidate.end - 0.3, b.upperBound - pool[i].candidate.end < 5 { pool[i].candidate.end = min(duration, b.upperBound + 0.8) }
                    if b.upperBound <= words.lowerBound + 0.1 { pool[i].candidate.start = max(pool[i].candidate.start, min(words.lowerBound, b.upperBound)) }
                }
                // A lesson drawn on black is black all the way through. That is its background and not a fade.
                let black = found.reduce(0) { $0 + min($1.upperBound, d.candidate.end) - max($1.lowerBound, d.candidate.start) }
                guard black < d.candidate.duration * 0.25 else { continue }
                // In a game a short black is a death or a loading screen that people talk over, not the end of a part.
                let game = focus == .gaming
                let inside = found.filter { b in !(game && b.upperBound - b.lowerBound < 6 && s[d.range].contains { $0.end > b.lowerBound - 1.5 && $0.start < b.upperBound + 1.5 }) }.filter { $0.lowerBound < words.upperBound - 0.4 && $0.upperBound > words.lowerBound + 0.1 }.map { ($0.lowerBound + $0.upperBound) / 2 }
                if let limits = Self.section(around: d.core, s, inside), limits != d.limits {
                    pool.remove(at: i)
                    let core = max(d.core.lowerBound, limits.lowerBound)...min(d.core.upperBound, limits.upperBound)
                    if let n = draft(core, d.moment, d.candidate.proposedBy, story: d.story.map { $0.clamped(to: limits) }, limits, told: d.told) { var n = n; n.studied = d.studied; n.checked = n.range == d.range; pool.append(n) }
                }
                picked = Self.select(pool.map(\.candidate), count: preferences.count, duration: duration, target: preferences.target, topics: talk ? topics : nil)
            }
        }
        // "Switching sides" closes a round. What follows is another one.
        for i in picked.indices { let c = picked[i]; if let t = line.sight.texts.first(where: { $0.start > c.start + max(12, c.duration * 0.5) && $0.start < c.end - 1 && Self.closes($0.text) }) { picked[i].end = max(c.start + 12, t.start - 1.5) } }
        // A few calm words long after everything else belong to what comes next.
        for i in picked.indices {
            let c = picked[i], r = s.indices.filter { s[$0].start >= c.start - 0.1 && s[$0].end <= c.end + 0.3 }; guard r.count > 2 else { continue }
            let last = s[r.last!], before = s[r[r.count - 2]].end
            if last.start - before >= 5, last.end - last.start < 2.5, before - c.start >= 12, !last.text.contains("!") { picked[i].end = min(last.start - 0.2, before + 1) }
        }
        for d in pool where d.told != nil { log("pool \(d.candidate.id) core \(Int(s[d.core.lowerBound].start))-\(Int(s[d.core.upperBound].end)) story \(d.story.map { "\(Int(s[$0.lowerBound].start))-\(Int(s[$0.upperBound].end))" } ?? "-") \(Int(d.candidate.scores.overall)) \(d.candidate.proposedBy) told \(d.told != nil)") }
        progress?(1)
        if picked.isEmpty { notes.append("Nothing in this recording works as a clip on its own. PULSO looked closely at the best parts and could not find one with a clear event and ending.") }
        else if picked.count < preferences.count { notes.append("Found \(picked.count) strong \(picked.count == 1 ? "moment" : "moments")\(preferences.automatic ? "" : " instead of \(preferences.count)")." + (rejected > 0 ? " Turned down \(rejected) more that would not make sense on their own." : "")) }
        var out = Outcome(candidates: picked, notes: notes, focus: focus); out.genre = genre; out.adverts = adverts; return out
    }

    /// Phrases people use to close one subject and open another. The model often misses these.
    static let transitions = ["moving on", "it's time for", "it is time for", "give me the next", "next challenge", "next up", "let me check", "next question", "let's move", "let us move", "changing the subject", "before we go", "we're almost out", "we are almost out", "that's all for", "that is all for", "thanks for watching", "thank you for coming", "let's talk about", "let us talk about", "speaking of which"]
    static func changesSubject(_ s: Sentence) -> Bool { let t = s.text.lowercased().replacingOccurrences(of: "’", with: "'"); return transitions.contains { t.contains($0) } }

    static let housekeeping = ["hello everyone", "hey everyone", "hi everyone", "hello guys", "what's up guys", "welcome back", "welcome to the", "can you hear me", "the sound", "the lights", "my mic", "the schedule", "on the page", "on the website", "newsletter", "subscribe", "sponsor", "follow me on", "link in the", "give me a moment", "give me a second", "one second"]
    /// Where a clip should begin when it opens with greetings and technical checks: after the last of them,
    /// and after any remarks next to them that nothing later in the clip refers to.
    static func afterHousekeeping(_ r: ClosedRange<Int>, _ s: [Sentence]) -> Int {
        let front = r.prefix(max(1, r.count / 2))
        guard let last = front.last(where: { i in let t = s[i].text.lowercased().replacingOccurrences(of: "’", with: "'"); return housekeeping.contains { t.contains($0) } }) else { return r.lowerBound }
        var i = last + 1
        while i < front.last!, MetadataWriter.content(s[i].text).isDisjoint(with: s[(i + 1)...r.upperBound].reduce(into: Set<String>()) { $0.formUnion(MetadataWriter.content($1.text)) }) { i += 1 }
        return min(i, r.upperBound)
    }

    static let outros = ["like this up", "like this video", "like the video", "like and subscribe", "subscribe", "thanks for watching", "thank you for watching", "see you next", "see you in the next", "smash the like", "hit the like", "link in the", "follow me on", "peace out"]
    /// The last sentence before someone starts saying goodbye or asking for likes, looking only at the final few.
    static func beforeOutro(_ r: ClosedRange<Int>, _ s: [Sentence]) -> Int {
        let i = r.suffix(5).first { i in let t = s[i].text.lowercased().replacingOccurrences(of: "’", with: "'"); return outros.contains { t.contains($0) } }
        return i.map { max(r.lowerBound, $0 - 1) } ?? r.upperBound
    }

    /// Lower case words with their apostrophes and without punctuation.
    static func plain(_ t: String) -> String { t.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.joined(separator: " ") }
    /// "That did not happen." Ending right before such a line would leave viewers believing something the speaker took back.
    static func takesBack(_ t: String) -> Bool {
        let l = plain(t)
        return ["that did not happen", "that didn't happen", "that never happened", "just kidding", "i'm just kidding", "i'm kidding", "i'm joking", "i'm just joking", "that's not true", "that is not true", "that was a lie", "i'm lying", "no i'm kidding", "no i'm joking", "not really", "i made that up"].contains { l == $0 || l.hasPrefix($0 + " ") }
    }
    /// "Everything's fine until this happens." The thing itself comes next, so this is no place to stop.
    static func pointsAhead(_ t: String) -> Bool {
        let l = plain(t)
        return ["this happens", "this happened", "do this", "did this", "like this", "goes like this", "was this", "is this", "here's what happened", "here's why", "here's how", "the following"].contains { l.hasSuffix($0) } && !t.hasSuffix("?")
    }
    /// Words that only join a sentence to the one before it.
    static func hinge(_ t: String) -> Int {
        let l = t.lowercased(); guard !t.contains("?") else { return 0 }
        return l.hasPrefix("is that ") || l.hasPrefix("is, that ") || l.hasPrefix("which is that ") ? (l.hasPrefix("which") ? 3 : 2) : 0
    }
    /// Thanks, goodbyes and pointers to other videos. One such line can be part of a story, several are the end of the programme.
    static func farewell(_ lines: [String]) -> Bool {
        let cues = ["thank you for being here", "thanks for being here", "thank you for coming", "thanks for coming on", "thank you so much for", "absolute honor", "absolute honour", "been a pleasure", "link you to", "link below", "linked below", "check this video", "check out this video", "video for you", "watch next", "algorithm", "subscribe", "see you next", "we're done"]
        let t = lines.joined(separator: " ").lowercased().replacingOccurrences(of: "’", with: "'")
        return cues.filter { t.contains($0) }.count >= 3
    }
    static let adverts = ["don't forget to go to", "use code", "use my code", "promo code", "discount code", "sponsored by", "today's sponsor", "sponsor of", "brought to you by", "link in the description", "link in bio", "available now at"]
    private final class Known: @unchecked Sendable { let lock = NSLock(); var said: [String: Bool] = [:] }
    private static let known = Known()
    static func isAdvert(_ s: Sentence) -> Bool {
        let k = s.text; if let v = known.lock.withLock({ known.said[k] }) { return v }
        let v = readsAsAdvert(s); known.lock.withLock { if known.said.count > 40_000 { known.said = [:] }; known.said[k] = v }; return v
    }
    private static func readsAsAdvert(_ s: Sentence) -> Bool {
        let t = s.text.lowercased().replacingOccurrences(of: "’", with: "'")
        return (adverts + outros).contains { t.contains($0) } || t.range(of: #"\b[a-z0-9-]+\.(com|gg|net|store|shop)\b"#, options: .regularExpression) != nil
    }
    /// The moment without an advert or a plea for likes at its end. Nothing is left when that is all it was, and then it is no moment.
    static func withoutAdvert(_ core: ClosedRange<Int>, _ s: [Sentence]) -> ClosedRange<Int>? {
        guard let ad = core.suffix(5).first(where: { isAdvert(s[$0]) }) else { return core }
        return ad > core.lowerBound ? core.lowerBound...(ad - 1) : nil
    }
    /// The last sentence that still belongs to the moment when an advert or a goodbye follows it. A greeting said right before
    /// the advert, after a long silence, opens the next part of the video, so it is left out too.
    static func beforeAdvert(_ core: ClosedRange<Int>, _ s: [Sentence]) -> Int {
        guard core.upperBound + 1 < s.count, let ad = ((core.upperBound + 1)..<s.count).first(where: { isAdvert(s[$0]) }) else { return s.count - 1 }
        let opens = ((max(core.upperBound, ad - 3) + 1)...ad).last { s[$0].start - s[$0 - 1].end > 4 }
        return (opens ?? ad) - 1
    }

    private static let starts = #"\b(y'?all ready|are you ready|you ready|ready\?|first (one )?to|let'?s go|my turn|here we go|wanna go again|last (one|round|try|chance)|three,? two,? one|if (he|she|i|we|it|they) (makes?|gets?|wins?|miss(es)?|loses?|wants?|scores?|hits?))\b"#
    /// Where the attempt that ends in the result at `time` began: the last "Ready? Let's go" far enough ahead of it to leave
    /// room for the attempt itself, together with the lines right before that explain the rules.
    func attemptStart(_ time: Double, before core: ClosedRange<Int>, _ act: ClosedRange<Int>, _ s: [Sentence]) -> Int? {
        func cue(_ i: Int) -> Bool { s[i].text.lowercased().replacingOccurrences(of: "’", with: "'").range(of: Self.starts, options: .regularExpression) != nil }
        let room = preferences.flexMaximum, end = max(s[core.upperBound].end, time)
        guard act.lowerBound < core.upperBound, var i = (act.lowerBound...core.upperBound).last(where: { cue($0) && time - s[$0].start >= 10 && end - s[$0].start <= room }) else { return nil }
        while i > act.lowerBound, s[i].start - s[i - 1].end < 2.5, end - s[i - 1].start <= room, cue(i - 1) || !s[i - 1].isComplete || (i - 2 >= act.lowerBound && cue(i - 2)) { i -= 1 }
        return i
    }

    /// The attempt and its result together. When a long celebration leaves no room for the attempt, the celebration is cut short:
    /// people want to see the race more than the end of the cheering.
    func attempt(_ time: Double, _ core: ClosedRange<Int>, _ act: ClosedRange<Int>, _ s: [Sentence]) -> ClosedRange<Int>? {
        for last in core.reversed() where last == core.upperBound || s[last].end >= time {
            let c = min(core.lowerBound, last)...last
            if let i = attemptStart(time, before: c, act, s) { return i...last }
        }
        return nil
    }

    /// How far the story around `core` reaches, within what one clip could hold.
    func extent(_ core: ClosedRange<Int>, _ s: [Sentence], _ model: any LanguageModel) async throws -> ClosedRange<Int> {
        let room = preferences.flexMaximum, clip = s[core].map(\.text).joined(separator: " ")
        var after: [Int] = [], before: [Int] = []
        var j = core.upperBound + 1
        while j < s.count, after.count < 14, s[j].end - s[core.lowerBound].start <= room, !Self.changesSubject(s[j]) { after.append(j); j += 1 }
        var i = core.lowerBound - 1
        while i >= 0, before.count < 8, s[core.upperBound].end - s[i].start <= room { before.append(i); if Self.changesSubject(s[i]) { break }; i -= 1 }
        let a = try await model.belongs(after.map { s[$0].text }, to: clip, after: true)
        let b = try await model.belongs(before.reversed().map { s[$0].text }, to: clip, after: false)
        let last = zip(after, a).prefix { $0.1 }.last?.0 ?? core.upperBound
        let first = zip(before, b.reversed()).prefix { $0.1 }.last?.0 ?? core.lowerBound
        return first...last
    }

    /// How well a sentence works as the first thing a stranger hears. Zero or less rules it out.
    func beginning(_ i: Int, _ s: [Sentence]) -> Double {
        let x = s[i], text = x.text, words = x.words.map(\.bare)
        guard words.count >= 4, text.first(where: \.isLetter)?.isLowercase != true else { return 0 }
        var v = 1 - openingPenalty(x, after: i > 0 ? s[i - 1] : nil) * 1.5
        if let f = words.first, ["and", "but", "so", "because", "or", "also", "then", "plus", "well", "okay"].contains(f) { v -= 0.45 }
        if text.contains("?") { v += 0.35 }
        if i > 0 { v += min(0.3, max(0, x.start - s[i - 1].end) * 0.3) }
        if !Set(words.dropFirst().prefix(5)).isDisjoint(with: ["that", "this", "those", "these", "it", "them", "he", "she"]), !text.contains("?") { v -= 0.2 }
        return v
    }
    static let nods: Set<String> = ["yeah", "yes", "right", "interesting", "exactly", "wow", "okay", "ok", "mm", "hmm", "great", "correct", "absolutely", "true", "totally", "sure", "really"]
    /// How well a sentence works as the last thing heard. A thought usually lands just before the other person nods or asks something new.
    func closing(_ i: Int, _ s: [Sentence]) -> Double {
        let x = s[i], words = x.words.map(\.bare)
        guard x.isComplete, words.count >= 4, !x.text.contains("?"), let last = words.last, !Self.nods.contains(last) else { return 0 }
        // An invitation to think of something is a set-up for what follows.
        if words.starts(with: ["think", "about"]) || words.starts(with: ["let", "me"]) || ["imagine", "listen", "watch", "picture", "suppose"].contains(words[0]) { return 0 }
        var v = 0.6
        guard i + 1 < s.count else { return v + 0.5 }
        let n = s[i + 1], next = n.words.map(\.bare)
        if let f = next.first, Self.nods.contains(f), next.count <= 4 { v += 0.4 } else if n.text.contains("?") { v += 0.3 }
        if Self.changesSubject(n) { v += 0.5 }
        if let f = next.first, ["because", "and", "but", "so", "which", "or", "that's", "it's"].contains(f) { v -= 0.3 }
        return v + min(0.4, max(0, n.start - x.end - 0.2) * 0.4)
    }
    /// A complete thought in a conversation: a first line that needs nothing before it, and a last line where the point has landed.
    /// Candidates come from how the sentences are built, and the model picks among them by reading. Nil leaves the usual fitting.
    func arc(_ core: ClosedRange<Int>, _ near: ClosedRange<Int>, _ s: [Sentence], _ model: any LanguageModel) async throws -> ClosedRange<Int>? {
        let most = preferences.flexMaximum, least = max(20, preferences.flexMinimum)
        func leading(_ r: [Int], _ v: (Int) -> Double) -> [Int] { Array(r.map { ($0, v($0)) }.filter { $0.1 > 0.2 }.sorted { $0.1 > $1.1 }.prefix(5).map(\.0)).sorted() }
        var from = core.lowerBound; while from > 0, s[core.lowerBound].start - s[from - 1].start <= 45, !Self.changesSubject(s[from]) { from -= 1 }
        let starts = leading(Array(from...(core.lowerBound + core.count / 3))) { self.beginning($0, s) - (near.contains($0) || $0 >= near.lowerBound - 1 ? 0 : 0.25) }
        guard !starts.isEmpty else { return nil }
        let passage = { (a: Int, b: Int) in s[a...b].map(\.text).joined(separator: " ") }
        let point = passage(core.lowerBound, core.upperBound)
        let a = starts.count == 1 ? starts[0] : starts[try await model.pick(starts.map { passage($0, min(s.count - 1, $0 + 1)) }, for: point, ending: false) ?? starts.count - 1]
        var ends: [Int] = [], j = max(a, core.upperBound - core.count / 3)
        while j < s.count, s[j].end - s[a].start <= most { if s[j].end - s[a].start >= least { ends.append(j) }; if j + 1 < s.count, Self.changesSubject(s[j + 1]) { break }; j += 1 }
        ends = leading(ends) { self.closing($0, s) - ($0 <= near.upperBound + 2 ? 0 : 0.15) }
        guard !ends.isEmpty else { return nil }
        // A long clip has to be the only way to finish the thought. Otherwise it tends to run on into the next subject.
        let brief = ends.filter { s[$0].end - s[a].start <= 80 }; if brief.count >= 2 { ends = brief }
        var b = ends.count == 1 ? ends[0] : ends[try await model.pick(ends.map { e in "\u{201C}\(passage(max(a, e - 1), e))\u{201D}" + (e + 1 < s.count ? " (what comes next: \u{201C}\(s[e + 1].text.prefix(120))\u{201D})" : "") }, for: passage(a, ends.last!), ending: true) ?? ends.count / 2]
        // A one-word answer to the last line is the end of it: "You are the worst podcaster in the world." "Absolutely."
        if b + 1 < s.count, s[b + 1].start - s[b].end < 1.5, s[b + 1].words.count <= 2, let w = s[b + 1].words.first?.bare, ["absolutely", "never", "nope", "no", "nothing", "always", "everything", "nobody"].contains(w) { b += 1 }
        // What is taken back in the next breath has to be taken back in the clip too.
        if b + 1 < s.count, Self.takesBack(s[b + 1].text) { b += 1 }
        log("arc: core \(clock(s[core.lowerBound].start)) starts \(starts.map { clock(s[$0].start) }) took \(clock(s[a].start)), ends \(ends.map { clock(s[$0].end) }) took \(clock(s[b].end))")
        return a...b
    }

    /// Reading a long conversation passage by passage, the model gives nearly every opening a 10. Such a rating says nothing, so each
    /// one is placed among all the others instead: from 3 for the lowest to 9 for the highest, and the middle when all are equal.
    static func evened(_ m: [(ClosedRange<Int>, Moment?)]) -> [(ClosedRange<Int>, Moment?)] {
        let all = m.compactMap(\.1); guard all.count >= 6 else { return m }
        func place(_ k: KeyPath<Moment, Double>) -> (Double) -> Double {
            let v = all.map { $0[keyPath: k] }
            return { x in let below = Double(v.filter { $0 < x }.count), same = Double(v.filter { $0 == x }.count); return 3 + 6 * (below + same / 2) / Double(v.count) }
        }
        let hook = place(\.hook), interest = place(\.interest), payoff = place(\.payoff)
        return m.map { r, x in guard var x else { return (r, nil) }; x.hook = hook(x.hook); x.interest = interest(x.interest); x.payoff = payoff(x.payoff); return (r, x) }
    }

    /// The model sometimes proposes one story as two neighbouring pieces.
    func join(_ m: [(ClosedRange<Int>, Moment)], _ s: [Sentence]) -> [(ClosedRange<Int>, Moment)] {
        var out: [(ClosedRange<Int>, Moment)] = []
        for x in m.sorted(by: { $0.0.lowerBound < $1.0.lowerBound }) {
            if let l = out.last, x.0.lowerBound <= l.0.upperBound + 1 {
                let hi = max(l.0.upperBound, x.0.upperBound)
                if s[hi].end - s[l.0.lowerBound].start <= preferences.flexMaximum {
                    out[out.count - 1] = (l.0.lowerBound...hi, x.1.interest > l.1.interest ? x.1 : l.1); continue
                }
            }
            out.append(x)
        }
        return out
    }

    /// The sentences between the breaks on either side of the larger part of `core`. Nil when nothing needs to change.
    static func section(around core: ClosedRange<Int>, _ s: [Sentence], _ breaks: [Double]) -> ClosedRange<Int>? {
        guard !breaks.isEmpty else { return nil }
        let edges = [-Double.infinity] + breaks.sorted() + [.infinity]
        let parts = zip(edges, edges.dropFirst()).compactMap { a, b -> ClosedRange<Int>? in
            let inside = s.indices.filter { (s[$0].start + s[$0].end) / 2 > a && (s[$0].start + s[$0].end) / 2 < b }
            return inside.isEmpty ? nil : inside.first!...inside.last!
        }
        func shared(_ p: ClosedRange<Int>) -> Double { p.overlaps(core) ? p.clamped(to: core).reduce(0) { $0 + s[$1].end - s[$1].start } : 0 }
        return parts.filter { $0.overlaps(core) }.max { shared($0) < shared($1) }
    }

    // MARK: Distinctness

    static func overlap(_ a: ClosedRange<Double>, _ b: ClosedRange<Double>) -> Double {
        let o = min(a.upperBound, b.upperBound) - max(a.lowerBound, b.lowerBound)
        return max(0, o) / max(0.001, min(a.upperBound - a.lowerBound, b.upperBound - b.lowerBound))
    }
    static func similarity(_ a: String, _ b: String) -> Double {
        func grams(_ s: String) -> Set<String> {
            let w = s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            return w.count < 3 ? Set(w) : Set((0...(w.count - 3)).map { w[$0..<($0 + 3)].joined(separator: " ") })
        }
        let x = grams(a), y = grams(b)
        return x.isEmpty || y.isEmpty ? 0 : Double(x.intersection(y).count) / Double(min(x.count, y.count))
    }
    /// Strongest first, skipping repeats and gently favouring parts of the recording not yet used.
    static func select(_ all: [Candidate], count: Int, duration: Double, target: Double, topics: Topics? = nil) -> [Candidate] {
        var pool = all, out: [Candidate] = []
        func zone(_ c: Candidate) -> Int { Int(c.start / max(1, duration) * 10) }
        while out.count < count, !pool.isEmpty {
            // Much shorter than asked for costs a little, so it needs to be clearly better.
            func same(_ c: Candidate) -> Double { topics.map { t in out.map { max(0, t.likeness($0, c) - 0.42) * 70 }.max() ?? 0 } ?? 0 }
            func value(_ c: Candidate) -> Double { c.scores.overall - same(c) - max(0, target * 0.45 - c.duration) / target * 25 - 3 * Double(out.filter { zone($0) == zone(c) }.count) - 14 * Double(out.filter { $0.part != nil && $0.part == c.part }.count) }
            let i = pool.indices.max { value(pool[$0]) < value(pool[$1]) }!, c = pool.remove(at: i)
            out.append(c)
            pool.removeAll { overlap($0.start...$0.end, c.start...c.end) > 0.2 || similarity($0.excerpt, c.excerpt) > 0.5 || (topics?.likeness($0, c) ?? 0) > 0.72 }
        }
        return out.sorted { $0.scores.overall > $1.scores.overall }
    }
}
