import Foundation

/// The words that go with a clip on each platform.
public enum PostPlace: String, Codable, CaseIterable, Sendable {
    case tiktok = "TikTok", shorts = "YouTube Shorts", reels = "Instagram Reels"
    /// The strictest limit found on 2026-12-23. TikTok's own app may allow more than its posting service does.
    public var limit: Int { self == .shorts ? 5000 : 2200 }
    /// Instagram allows five. PULSO keeps to that everywhere, because more adds nothing.
    static let tags = 5
    public static let most = tags
    public func tags(_ all: [String]) -> [String] {
        var seen = Set<String>(); let own = all.filter { seen.insert($0.lowercased()).inserted }
        return self == .shorts ? own.filter { $0.lowercased() != "#shorts" }.prefix(Self.tags - 1) + ["#shorts"] : Array(own.prefix(Self.tags))
    }

    public struct Post: Hashable, Sendable {
        /// Only YouTube has a separate title.
        public var title: String?
        public var text: String
        public var all: String { [title, text].compactMap { $0 }.joined(separator: "\n\n") }
    }
    public func post(_ m: ClipMetadata, title: String, credit: String?) -> Post {
        let kept = tags(m.hashtags)
        let end = [kept.joined(separator: " "), credit ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
        // Only the first line shows before "more" on TikTok and Instagram, so the title leads there.
        let body = self == .shorts ? m.description : [title, m.description].filter { !$0.isEmpty }.joined(separator: "\n\n")
        let room = max(0, limit - end.count - 2)
        return Post(title: self == .shorts ? Self.short(title, 100) : nil, text: [Self.short(body, room), end].filter { !$0.isEmpty }.joined(separator: "\n\n"))
    }
    /// Cut between words, never inside one.
    static func short(_ s: String, _ n: Int) -> String {
        guard s.count > n else { return s }; guard n > 1 else { return "" }
        let cut = s.prefix(n - 1); return (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}
