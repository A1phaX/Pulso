import Foundation

/// New videos of a channel, or the videos of a playlist, read from the public feed YouTube keeps for feed readers. Nothing is downloaded by looking.
public struct Channel: Codable, Identifiable, Hashable, Sendable {
    public struct Upload: Codable, Identifiable, Hashable, Sendable {
        public var id: String, title: String, link: String, published: Date
    }
    public var id: String { feed.absoluteString }
    public var feed: URL, name: String, link: String
    /// Uploads after this moment are new. A playlist lists everything it holds.
    public var since: Date
    /// Taken up or put away already.
    public var handled: Set<String> = []
    public var uploads: [Upload] = []
    /// Makes clips of each new video without being asked. Off until the person turns it on.
    public var byItself = false
    public var fresh: [Upload] { uploads.filter { $0.published > since && !handled.contains($0.id) }.sorted { $0.published > $1.published } }

    public static func isPlaylist(_ l: String) -> Bool { playlist(l) != nil }
    static func playlist(_ l: String) -> String? {
        guard let c = URLComponents(string: l.trimmingCharacters(in: .whitespaces)), site(c.host), c.path.hasPrefix("/playlist") else { return nil }
        return c.queryItems?.first { $0.name == "list" }?.value.flatMap { ok($0) ? $0 : nil }
    }
    private static func site(_ h: String?) -> Bool { ["youtube.com", "www.youtube.com", "m.youtube.com"].contains(h?.lowercased() ?? "") }
    private static func ok(_ s: String) -> Bool { !s.isEmpty && s.count < 80 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) } }
    /// A link to a channel or playlist rather than to one video.
    public static func isLink(_ l: String) -> Bool {
        if isPlaylist(l) { return true }
        guard let c = URLComponents(string: l.trimmingCharacters(in: .whitespaces)), site(c.host) else { return false }
        let p = c.path.split(separator: "/"); return p.first?.hasPrefix("@") == true || p.count >= 2 && ["channel", "c", "user"].contains(p[0])
    }
    static func feedInside(_ page: String) -> URL? {
        for x in [#"feeds/videos\.xml\?channel_id=(UC[\w-]{22})"#, #""(?:externalId|channelId)":"(UC[\w-]{22})""#] {
            if let r = page.range(of: x, options: .regularExpression), let i = page[r].range(of: #"UC[\w-]{22}"#, options: .regularExpression) { return URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(page[r][i])") }
        }
        return nil
    }
    private static func get(_ u: URL) async throws -> String {
        var r = URLRequest(url: u, timeoutInterval: 25); r.httpShouldHandleCookies = false
        let (d, a): (Data, URLResponse)
        do { (d, a) = try await URLSession.shared.data(for: r) } catch is CancellationError { throw CancellationError() } catch { throw PulsoError("YouTube could not be reached. Check the internet connection.") }
        let code = (a as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw PulsoError(code == 404 ? "YouTube has no channel or playlist at that link." : "YouTube did not answer as expected (\(code)). PULSO will try again later.") }
        return String(decoding: d, as: UTF8.self)
    }
    public static func find(_ link: String, now: Date = Date()) async throws -> Channel {
        let l = link.trimmingCharacters(in: .whitespaces); guard isLink(l), let page = URL(string: l) else { throw PulsoError("That is not a link to a YouTube channel or playlist.") }
        let feed: URL, parts = page.path.split(separator: "/").map(String.init)
        if let p = playlist(l) { feed = URL(string: "https://www.youtube.com/feeds/videos.xml?playlist_id=\(p)")! }
        else if parts.count >= 2, parts[0] == "channel", ok(parts[1]) { feed = URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=\(parts[1])")! }
        else if let f = feedInside(try await get(page)) { feed = f }
        else { throw PulsoError("YouTube did not say which channel this is. Open one of its videos, click the channel name there and use that link.") }
        let r = FeedReader.read(try await get(feed)); guard !r.name.isEmpty else { throw PulsoError("That channel has no public list of videos.") }
        return Channel(feed: feed, name: r.name, link: l, since: isPlaylist(l) ? .distantPast : now, uploads: r.uploads)
    }
    /// When to look again by itself: every half hour, and after a refusal an hour later, then two, then four at most.
    public struct Pace: Codable, Sendable, Equatable {
        public var last: Date?, wait = 1800.0
        public init() {}
        public func due(_ now: Date = Date()) -> Bool { guard let last, now >= last else { return true }; return now.timeIntervalSince(last) >= wait }
        public mutating func looked(refused: Bool, _ now: Date = Date()) { last = now; wait = refused ? min(14400, max(3600, wait > 1800 ? wait * 2 : 0)) : 1800 }
    }
    public mutating func refresh() async throws { uploads = FeedReader.read(try await Self.get(feed)).uploads; handled.formIntersection(uploads.map(\.id)) }
}

final class FeedReader: NSObject, XMLParserDelegate {
    private var name = "", uploads: [Channel.Upload] = [], now: [String: String] = [:], inside = false, text = ""
    static func read(_ xml: String) -> (name: String, uploads: [Channel.Upload]) {
        let r = FeedReader(), p = XMLParser(data: Data(xml.utf8)); p.shouldResolveExternalEntities = false; p.delegate = r; p.parse(); return (r.name, r.uploads)
    }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        text = ""; if e == "entry" { inside = true; now = [:] }; if e == "link", inside, a["rel"] == "alternate" { now["link"] = a["href"] }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if e == "entry" {
            inside = false
            if let i = now["yt:videoId"], i.count < 20, i.allSatisfy({ $0.isLetter || $0.isNumber || "-_".contains($0) }), let d = now["published"].flatMap({ ISO8601DateFormatter().date(from: $0) }) {
                uploads.append(.init(id: i, title: now["title"] ?? i, link: "https://www.youtube.com/watch?v=\(i)", published: d))
            }
        } else if inside { if now[e] == nil { now[e] = t } } else if e == "title", name.isEmpty { name = t }
        text = ""
    }
}
