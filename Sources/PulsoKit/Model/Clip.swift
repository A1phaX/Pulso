import Foundation

public enum Category: String, Codable, CaseIterable, Sendable {
    case funny, unexpected, educational, emotional, controversial, interesting, gaming, reaction, storytelling, debate, motivational
}

/// What kind of thing happens in a clip. Gaming and streamer moments are told apart because they need different setups.
public enum MomentKind: String, Codable, CaseIterable, Sendable {
    case win = "unexpected win", loss = "defeat", closeCall = "close call", mistake = "funny mistake", play = "impressive play", discovery, glitch, confrontation, challenge
    case laughter = "people laughing at something", reaction = "reaction to something shown or said", statement = "surprising statement", argument, embarrassment, misunderstanding, punchline = "joke with a punchline"
    case story = "personal story", lesson = "useful explanation", insight = "unexpected insight", advice = "practical advice", confession = "personal revelation", answer = "question with a strong answer", nothing = "nothing in particular"
    public var label: String {
        switch self {
        case .win: "Win"; case .loss: "Defeat"; case .closeCall: "Close call"; case .mistake: "Mistake"; case .play: "Impressive play"; case .laughter: "Laughter"; case .reaction: "Reaction"
        case .statement: "Surprising statement"; case .punchline: "Punchline"; case .story: "Story"; case .lesson: "Explanation"; case .confession: "Revelation"; case .answer: "Question and answer"; case .nothing: "Conversation"
        default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }
    static let gaming: Set<MomentKind> = [.win, .loss, .closeCall, .mistake, .play, .discovery, .glitch, .confrontation, .challenge, .reaction]
    static let streamer: Set<MomentKind> = [.laughter, .reaction, .statement, .argument, .challenge, .embarrassment, .misunderstanding, .punchline, .win, .loss, .mistake, .discovery]
}

/// What the recording is, which decides what counts as a moment.
public enum ContentFocus: String, Codable, CaseIterable, Sendable {
    case automatic, gaming, streamer, conversation, recitation
    public var label: String { switch self { case .automatic: "Work it out"; case .gaming: "Gaming"; case .streamer: "Streamer"; case .conversation: "Talk or podcast"; case .recitation: "Quran recitation" } }
}

/// Each dimension is 0...100. `engagement` is how interesting the moment is and `emotion` how entertaining.
public struct Scores: Codable, Hashable, Sendable {
    public var hook = 0.0, engagement = 0.0, emotion = 0.0, context = 0.0, coherence = 0.0, payoff = 0.0, standalone = 0.0, relevance = 0.0, shareability = 0.0, audio = 0.0, visual = 0.0
    public var clarity = 0.0, surprise = 0.0, impact = 0.0, pacing = 0.0, captions = 0.0
    /// What a viewer learns, and how fresh it is.
    public var insight = 0.0, originality = 0.0
    /// The kind of recording these were judged as. Talk is weighed differently from play.
    public var lens: ContentFocus? = nil
    public var genre: Genre.Kind? = nil
    public init() {}
    public static let weights: [(String, KeyPath<Scores, Double>, Double)] = [
        ("Context completeness", \.context, 0.14), ("Event clarity", \.clarity, 0.08), ("Story coherence", \.coherence, 0.10), ("Payoff", \.payoff, 0.14), ("Standalone watchability", \.standalone, 0.10),
        ("Hook strength", \.hook, 0.10), ("Interest", \.engagement, 0.07), ("Entertainment", \.emotion, 0.08), ("Surprise", \.surprise, 0.05), ("Emotional impact", \.impact, 0.03), ("Relevance", \.relevance, 0.03),
        ("Pacing", \.pacing, 0.03), ("Visual clarity", \.visual, 0.02), ("Audio clarity", \.audio, 0.02), ("Caption readability", \.captions, 0.01),
    ]
    /// For talk: what is said matters more than how loudly people react to it.
    public static let talk: [(String, KeyPath<Scores, Double>, Double)] = [
        ("Informational value", \.insight, 0.14), ("Standalone context", \.context, 0.12), ("Story completeness", \.coherence, 0.12), ("Conclusion", \.payoff, 0.12), ("Opening strength", \.hook, 0.10), ("Audience interest", \.engagement, 0.10),
        ("Originality", \.originality, 0.08), ("Clear subject", \.clarity, 0.06), ("Emotional engagement", \.impact, 0.06), ("Curiosity", \.surprise, 0.05), ("Shareability", \.shareability, 0.05),
    ]
    public var weighting: [(String, KeyPath<Scores, Double>, Double)] {
        let base = lens == .conversation ? Self.talk : Self.weights; guard let e = genre?.emphasis, !e.isEmpty else { return base }
        let w = base.map { ($0.0, $0.1, $0.2 * (e[$0.1] ?? 1)) }, sum = w.reduce(0) { $0 + $1.2 }; return w.map { ($0.0, $0.1, $0.2 / sum) }
    }
    /// Whether the clip works as a story for someone who never saw the recording.
    public var story: Double { (context + clarity + coherence + payoff + standalone) / 5 }
    /// The contextual quality score. A clip can only be a little better than its story, however good it looks and sounds.
    public var overall: Double { min(story + 12, weighting.reduce(0) { $0 + self[keyPath: $1.1] * $1.2 }) }
    /// Separate from quality: how likely people are to stop, react and share. An estimate, not a prediction.
    public var potential: Double { hook * 0.3 + engagement * 0.25 + emotion * 0.2 + shareability * 0.25 }
    public var potentialLabel: String { potential >= 68 ? "High" : potential >= 50 ? "Medium" : "Low" }
}

/// What happens in a clip, in the order an editor would think about it.
public struct Story: Codable, Hashable, Sendable {
    public var who = "", setup = "", event = "", ending = "", appeal = ""
    /// What made people react. A reaction without it means nothing to a stranger.
    public var cause = ""
    public var kind = MomentKind.nothing
    /// 0 when the material does not explain what happens, 1 when partly, 2 when it does.
    public var clear = 1
    public init(who: String = "", setup: String = "", event: String = "", ending: String = "", appeal: String = "") { self.who = who; self.setup = setup; self.event = event; self.ending = ending; self.appeal = appeal }
    public var isEmpty: Bool { event.isEmpty }
    public var text: String { "Who: \(who)\nSetup: \(setup)\nWhat happens: \(event)\(cause.isEmpty ? "" : "\nWhat caused it: \(cause)")\nEnding: \(ending)" }
}

public struct ClipMetadata: Codable, Hashable, Sendable {
    public var titles: [String] = []
    public var hooks: [String] = []
    public var description = ""
    public var hashtags: [String] = []
    public var platform = "TikTok"
    public var thumbnailText = ""
    /// What the people in the clip compete at or do, such as "long jump". Used to build titles.
    public var activity: String?
    /// A sentence the model picked as the most striking. Only used when it was really said.
    public var quote: String?
    public init() {}
}

public struct Candidate: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var start: Double
    public var end: Double
    public var category: Category
    public var scores: Scores
    /// Evidence for the selection, in plain language.
    public var reasons: [String]
    /// What holds the clip back, in plain language.
    public var concerns: [String] = []
    public var story: Story? = nil
    /// Where the contest or chapter this clip belongs to begins, when the recording shows one.
    public var part: Double? = nil
    /// Why this clip was chosen, for the person reviewing it.
    public var explanation = ""
    public var excerpt: String
    public var proposedBy: String
    public var metadata: ClipMetadata
    /// Captions the person corrected.
    public var correction: Correction? = nil
    /// Where the person placed the picture, as the centre of the crop. Nil leaves it to PULSO.
    public var crop: Placement? = nil
    public var favourite: Bool? = nil
    /// The question a clip from an interview answers, as a title.
    public var asks: String? = nil
    public var stickers: [Sticker]? = nil
    /// Captions in other languages, by language.
    public var translated: [String: TranslatedWords]? = nil
    public struct Placement: Codable, Hashable, Sendable { public var x: Double, y: Double
        /// 1 fills the frame, more is closer, less shows more of the picture.
        public var zoom: Double?
        public init(x: Double, y: Double, zoom: Double? = nil) { self.x = x; self.y = y; self.zoom = zoom } }
    public var duration: Double { end - start }
    public var title: String { metadata.titles.first ?? String(excerpt.prefix(60)) }
}

public struct HighlightPreferences: Codable, Hashable, Sendable {
    public var count = 10
    /// Lets the length of the recording set the most clips worth having. It is a ceiling, never a target.
    public var automatic = true
    public static func most(_ duration: Double) -> Int { duration < 1800 ? 5 : duration < 3600 ? 7 : duration < 7200 ? 10 : 12 }
    public var target = 45.0
    public var minimum = 15.0
    public var maximum = 90.0
    public var avoid: Set<Category> = []
    public var focus = ContentFocus.automatic
    public var useLanguageModel = true
    public init() {}
    /// Clips may run past the target when the story needs it, never past `maximum`.
    public var flexMaximum: Double { min(maximum, target * stretch) }
    /// How far past the target a clip may run. A complete thought in a conversation needs more room than a reaction.
    var stretch = 1.5
    public var flexMinimum: Double { min(target, max(minimum, target * 0.45)) }
}

public enum AspectRatio: String, Codable, CaseIterable, Sendable {
    case vertical = "9:16", landscape = "16:9", square = "1:1", portrait = "4:5"
    public var size: (width: Int, height: Int) {
        switch self {
        case .vertical: (1080, 1920)
        case .landscape: (1920, 1080)
        case .square: (1080, 1080)
        case .portrait: (1080, 1350)
        }
    }
}

public enum FramingMode: String, Codable, CaseIterable, Sendable {
    /// `speaker` works the layout out by itself, including a player's camera over a game. `gameplay` asks for that layout.
    case speaker, face, center, manual, original, blur, gameplay
    /// Whether faces decide the framing.
    public var tracks: Bool { [.speaker, .face, .gameplay].contains(self) }
}

public struct ExportSettings: Codable, Hashable, Sendable {
    public var aspect = AspectRatio.vertical
    public var framing = FramingMode.speaker
    /// Horizontal and vertical crop centre for manual framing, 0...1.
    public var manualX = 0.5
    public var manualY = 0.5
    public var manualZoom: Double?
    public var fps = 30
    public var bitrate = 10_000_000
    /// Fetch the seconds of each clip again in the largest picture the site has, where cropping would enlarge the downloaded one.
    public var fine = true
    public var loudness = -14.0
    public var captions = true
    public var style = CaptionStyle.boldPop
    /// Captions and title each follow the kind of recording until the person picks a style.
    public var automaticLook = true, automaticTitle = true
    /// The look that fits this sort of recording, for whatever the person has not chosen themselves.
    public mutating func suit(_ f: ContentFocus?, _ g: Genre.Kind?) {
        if f == .recitation {
            // The sound of a recitation is left as it is, whatever was chosen for other videos.
            captions = false; tighten = false; effects = false; music = nil; musicFile = nil; pulse = 0; beat = nil; glide = nil; extras.trims = false; extras.emoji = false; extras.punch = false; extras.bleep = .off; extras.clean = 0
            if automaticTitle { title = TitleStyle.preset("Interview") ?? title }
            return
        }
        suit(f)
        // The kind of talk only matters for talk. A game keeps the lively look of a game.
        guard let g, automaticLook, f != .gaming, f != .streamer else { return }
        let name = switch g { case .conversation, .other: "Conversation"; case .lesson, .review: "Clean White"; case .speech, .documentary: "Cinematic"; case .news: "Professional Interview"; case .faith: "Minimal"; case .comedy, .sport, .performance: "Bold Pop" }
        if let s = CaptionStyle.preset(name) { style = s }
    }
    public mutating func suit(_ f: ContentFocus?) { guard let f else { return }; if automaticLook { style = .suited(to: f); if f == .conversation { tighten = true; extras.trims = true } }; if automaticTitle { title = .suited(to: f) } }
    /// The opening title, separate from captions.
    public var titles = true
    public var title = TitleStyle.headline
    /// Leaves out parts of long stretches without speech.
    public var tighten = false
    public var grade = Grade.natural
    /// Steps a little closer and back again from one sentence to the next, 0 none to 1 strong.
    public var pulse = 0.0
    /// Fewest seconds between two steps, three unless chosen, and whether the view glides between them instead of stepping.
    public var beat: Double?, glide: Bool?
    /// Music under the clip. Off unless chosen, because the recording's own sound comes first.
    public var music: MusicMood?
    public var musicFile: URL?
    /// 0...1, before it steps back for speech.
    public var musicLevel = 0.5
    public var voiceLevel = 1.0
    public var effects = false
    public var effectsLevel = 0.5
    /// A size of the person's own, in pixels. Nil uses `aspect`.
    public var customWidth: Int?, customHeight: Int?
    public var extras = Extras()
    public init() {}
    /// The finished picture. Always even numbers, because H.264 needs them.
    public var size: (width: Int, height: Int) {
        guard let w = customWidth, let h = customHeight else { return aspect.size }
        func fit(_ v: Int) -> Int { min(3840, max(240, v)) / 2 * 2 }
        return (fit(w), fit(h))
    }
    /// The standard shape closest to the finished picture.
    public var shape: AspectRatio { let r = log(Double(size.width) / Double(size.height)); return AspectRatio.allCases.min { abs(log(Double($0.size.width) / Double($0.size.height)) - r) < abs(log(Double($1.size.width) / Double($1.size.height)) - r) }! }
    public var mixesSound: Bool { music != nil || musicFile != nil || effects || voiceLevel != 1 }
}

// MARK: Reading older files

// Projects saved by an earlier version lack the newer fields. They must open with sensible values, never lose edits.
extension KeyedDecodingContainer {
    func get<T: Decodable>(_ k: Key, _ d: T) -> T { (try? decodeIfPresent(T.self, forKey: k)) ?? d }
}
public extension Scores {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self); self.init()
        hook = c.get(.hook, 0); engagement = c.get(.engagement, 0); emotion = c.get(.emotion, 0); context = c.get(.context, 0); coherence = c.get(.coherence, 0); payoff = c.get(.payoff, 0)
        standalone = c.get(.standalone, 0); relevance = c.get(.relevance, 0); shareability = c.get(.shareability, 0); audio = c.get(.audio, 0); visual = c.get(.visual, 0)
        insight = c.get(.insight, engagement); originality = c.get(.originality, surprise); lens = c.get(.lens, nil); genre = c.get(.genre, nil)
        clarity = c.get(.clarity, context); surprise = c.get(.surprise, engagement); impact = c.get(.impact, emotion); pacing = c.get(.pacing, 60); captions = c.get(.captions, 60)
    }
}
public extension Story {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self); self.init()
        who = c.get(.who, ""); setup = c.get(.setup, ""); event = c.get(.event, ""); ending = c.get(.ending, ""); appeal = c.get(.appeal, ""); cause = c.get(.cause, ""); kind = c.get(.kind, .nothing); clear = c.get(.clear, 1)
    }
}
public extension Candidate {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id), start: try c.decode(Double.self, forKey: .start), end: try c.decode(Double.self, forKey: .end), category: c.get(.category, .interesting), scores: c.get(.scores, Scores()),
                  reasons: c.get(.reasons, []), concerns: c.get(.concerns, []), story: try? c.decodeIfPresent(Story.self, forKey: .story), part: try? c.decodeIfPresent(Double.self, forKey: .part),
                  explanation: c.get(.explanation, ""), excerpt: c.get(.excerpt, ""), proposedBy: c.get(.proposedBy, ""), metadata: c.get(.metadata, ClipMetadata()),
                  correction: c.get(.correction, nil), crop: c.get(.crop, nil), favourite: c.get(.favourite, nil), asks: c.get(.asks, nil), stickers: c.get(.stickers, nil), translated: c.get(.translated, nil))
    }
}
public extension HighlightPreferences {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self); self.init()
        count = c.get(.count, count); automatic = c.get(.automatic, true); target = c.get(.target, target); minimum = c.get(.minimum, minimum); maximum = c.get(.maximum, maximum); avoid = c.get(.avoid, avoid); focus = c.get(.focus, focus); useLanguageModel = c.get(.useLanguageModel, true)
    }
}
public extension ExportSettings {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self); self.init()
        aspect = c.get(.aspect, aspect); framing = c.get(.framing, framing); manualX = c.get(.manualX, manualX); manualY = c.get(.manualY, manualY); manualZoom = c.get(.manualZoom, manualZoom); fine = c.get(.fine, fine); fps = c.get(.fps, fps); bitrate = c.get(.bitrate, bitrate)
        loudness = c.get(.loudness, loudness); captions = c.get(.captions, captions); style = c.get(.style, style); automaticLook = c.get(.automaticLook, false); automaticTitle = c.get(.automaticTitle, false); titles = c.get(.titles, titles); title = c.get(.title, title); tighten = c.get(.tighten, tighten)
        grade = c.get(.grade, grade); pulse = c.get(.pulse, 0); beat = c.get(.beat, nil); glide = c.get(.glide, nil); music = c.get(.music, nil); musicFile = c.get(.musicFile, nil); musicLevel = c.get(.musicLevel, musicLevel); voiceLevel = c.get(.voiceLevel, 1); effects = c.get(.effects, false); effectsLevel = c.get(.effectsLevel, effectsLevel)
        extras = c.get(.extras, Extras()); customWidth = c.get(.customWidth, nil); customHeight = c.get(.customHeight, nil)
    }
}
