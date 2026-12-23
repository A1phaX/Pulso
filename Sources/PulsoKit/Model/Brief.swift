import Foundation

/// What the person wants. Every field is optional: with none filled in, PULSO decides from the material.
public struct Brief: Codable, Hashable, Sendable {
    /// The words to show, exactly as they should appear. PULSO never changes them.
    public var words = ""
    /// Who said it or where it comes from, such as a verse or an author.
    public var source = ""
    /// A description of the wanted video, in the person's own words.
    public var idea = ""
    /// Free text on purpose: any kind of content is welcome.
    public var category = ""
    public var platform = Platform.any
    public var style: String?
    public var duration: Double?
    public var music = MusicWish.automatic
    public var effects = true
    public var grade: String?
    public var pace = Pace.automatic
    public var aspect = AspectRatio.vertical
    public var seed = 1
    public var pictures: [URL] = [], videos: [URL] = [], voice: URL?, musicFile: URL?
    public init() {}
    public var isEmpty: Bool { words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pictures.isEmpty && videos.isEmpty && voice == nil }
}
public enum Platform: String, Codable, CaseIterable, Sendable { case any = "Any", tiktok = "TikTok", reels = "Instagram Reels", shorts = "YouTube Shorts", landscape = "YouTube, landscape"
    public var aspect: AspectRatio { self == .landscape ? .landscape : .vertical } }
public enum MusicWish: Codable, Hashable, Sendable { case automatic, none, mood(MusicMood) }
public enum Pace: String, Codable, CaseIterable, Sendable { case automatic = "Automatic", slow = "Slow", balanced = "Balanced", fast = "Fast"
    var factor: Double { switch self { case .slow: 1.4; case .fast: 0.62; default: 1 } } }
