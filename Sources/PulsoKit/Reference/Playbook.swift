import Foundation

/// PULSO's creative library: what was found out about short videos, with where it came from, and every style the person has measured.
/// Nothing here is a rule. The advice is mostly weak evidence and is labelled that way.
public struct Playbook: Codable, Sendable {
    public struct Entry: Identifiable, Hashable, Sendable {
        public enum Strength: String, Sendable { case none = "Weak: mostly opinion", low = "Low: advice from tool makers", medium = "Medium: includes a study" }
        public var name: String
        public var seconds: ClosedRange<Int>
        public var opening: String, ending: String, avoid: String
        public var wordsAtOnce: Int
        public var moods: [MusicMood], musicByDefault: Bool, mostEffects: Int
        public var strength: Strength, sources: [String]
        public var id: String { name }
    }
    /// When the sources below were read.
    public static let checked = "22 December 2026"
    public static let entries: [Entry] = [
        Entry(name: "Gaming and streams", seconds: 15...35, opening: "The peak, a raw reaction or the result, with 1 to 2 seconds before it", ending: "Within 2 seconds of the reaction", avoid: "Greetings, cropping out the action, music over the game's sound", wordsAtOnce: 4, moods: [.gaming, .energetic], musicByDefault: false, mostEffects: 3, strength: .low, sources: ["https://streamscharts.com/news/clip-strategy-one-stream-short-form-content", "https://blog.eklipse.gg/streaming-tips/what-to-clip-on-twitch.html"]),
        Entry(name: "Podcasts and interviews", seconds: 30...60, opening: "The strongest line, or who is speaking", ending: "When the thought is complete", avoid: "Welcome-back intros and black bars", wordsAtOnce: 5, moods: [.minimalist, .ambient], musicByDefault: false, mostEffects: 1, strength: .low, sources: ["https://www.soundstripe.com/blogs/how-to-clip-a-podcast", "https://creators.spotify.com/resources/grow/spotify-clips-drive-discovery"]),
        Entry(name: "Lessons", seconds: 30...60, opening: "A question, a surprising fact or a common mistake", ending: "After the opening question is answered", avoid: "Robotic voices and pictures of static pages", wordsAtOnce: 6, moods: [.minimalist, .documentary], musicByDefault: true, mostEffects: 2, strength: .medium, sources: ["https://arxiv.org/pdf/2601.18218", "https://news.uga.edu/science-on-social-media/"]),
        Entry(name: "Motivation", seconds: 20...45, opening: "A struggle people know, or the strongest line", ending: "The key line, then the music rises", avoid: "Cutting out pauses shorter than a second", wordsAtOnce: 3, moods: [.motivational, .cinematic, .emotional], musicByDefault: true, mostEffects: 1, strength: .none, sources: ["https://captions.ai/solutions/life-coaches-and-motivational-speakers"]),
        Entry(name: "Comedy", seconds: 15...45, opening: "The first word of the set-up", ending: "2 to 4 seconds after the biggest laugh", avoid: "Cutting the pause before a punchline, and added laughter", wordsAtOnce: 4, moods: [.comedy], musicByDefault: false, mostEffects: 1, strength: .low, sources: ["https://www.adobe.com/express/learn/blog/youtube-shorts-length-study", "https://descript.com/blog/article/learn-how-to-edit-a-comedy-clip-and-make-your-jokes-land"]),
        Entry(name: "Faith", seconds: 30...58, opening: "The strongest line, or a question", ending: "Just after the point lands", avoid: "Comic effects, and cutting a quotation short", wordsAtOnce: 7, moods: [.peaceful, .ambient], musicByDefault: false, mostEffects: 0, strength: .low, sources: ["https://reachrightstudios.com/blog/sermon-clips-for-social-media/"]),
    ]
    public static func entry(_ f: ContentFocus?, _ g: Genre.Kind?) -> Entry? {
        let n: String? = switch g { case .lesson, .review, .news, .documentary: "Lessons"; case .speech: "Motivation"; case .comedy: "Comedy"; case .faith: "Faith"; case .sport, .performance: nil
            case .conversation, .other, nil: f == .gaming || f == .streamer ? "Gaming and streams" : f == .conversation ? "Podcasts and interviews" : nil }
        return entries.first { $0.name == n }
    }

    // MARK: The person's own references

    public struct Saved: Codable, Identifiable, Hashable, Sendable {
        public var id: UUID, dna: ReferenceDNA, added: Date
        public init(dna: ReferenceDNA) { id = UUID(); self.dna = dna; added = Date() }
    }
    public var saved: [Saved] = []
    public init() {}
    static func file(_ home: URL) -> URL { home.appending(path: "library.json") }
    /// A damaged file is kept beside a new one, never thrown away.
    public static func load(_ home: URL) -> Playbook {
        let f = file(home); guard let d = try? Data(contentsOf: f) else { return Playbook() }
        if let p = try? JSONDecoder().decode(Playbook.self, from: d) { return p }
        try? FileManager.default.moveItem(at: f, to: home.appending(path: "library-damaged-\(Int(Date().timeIntervalSince1970)).json")); return Playbook()
    }
    public mutating func add(_ d: ReferenceDNA) { saved.removeAll { $0.dna.name == d.name }; saved.insert(Saved(dna: d), at: 0) }
    public mutating func remove(_ id: UUID) { saved.removeAll { $0.id == id } }
    public func save(_ home: URL) throws { try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true); try JSONEncoder().encode(self).write(to: Self.file(home), options: .atomic) }
}
