import Foundation
import Testing
@testable import PulsoKit

@Suite struct ChannelTests {
    let feed = """
    <?xml version="1.0" encoding="UTF-8"?><feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/" xmlns="http://www.w3.org/2005/Atom">
    <title>Nova Plays</title><author><name>Nova Plays</name></author>
    <entry><yt:videoId>abcDEF_-123</yt:videoId><title>I beat it &amp; cried</title><link rel="alternate" href="https://evil.example/x"/><published>2026-12-20T10:00:00+00:00</published><media:group><media:title>Other</media:title></media:group></entry>
    <entry><yt:videoId>old00000001</yt:videoId><title>Older</title><published>2026-11-01T10:00:00+00:00</published></entry></feed>
    """
    @Test func theFeedIsRead() {
        let r = FeedReader.read(feed); #expect(r.name == "Nova Plays" && r.uploads.map(\.title) == ["I beat it & cried", "Older"] && r.uploads[0].link == "https://www.youtube.com/watch?v=abcDEF_-123")
    }
    @Test func onlyUploadsAfterWatchingBeganAreNew() {
        var c = Channel(feed: URL(string: "https://www.youtube.com/feeds/videos.xml?channel_id=x")!, name: "Nova", link: "", since: ISO8601DateFormatter().date(from: "2026-12-01T00:00:00Z")!, uploads: FeedReader.read(feed).uploads)
        #expect(c.fresh.map(\.id) == ["abcDEF_-123"]); c.handled.insert("abcDEF_-123"); #expect(c.fresh.isEmpty)
    }
    @Test func channelLinksAreToldFromVideos() {
        for l in ["https://www.youtube.com/@Nova", "https://youtube.com/channel/UC1234567890123456789012", "https://www.youtube.com/playlist?list=PL12ab"] { #expect(Channel.isLink(l)) }
        for l in ["https://www.youtube.com/watch?v=abc&list=PL12", "https://youtu.be/abc", "https://evil.example/@Nova", "words"] { #expect(!Channel.isLink(l)) }
        #expect(Channel.feedInside(#"<link rel="alternate" type="application/rss+xml" href="https://www.youtube.com/feeds/videos.xml?channel_id=UCabcdefghijklmnopqrstuv">"#)?.query() == "channel_id=UCabcdefghijklmnopqrstuv")
    }
    @Test func aRefusalMakesTheNextLookWaitLonger() {
        var p = Channel.Pace(); let t = Date(timeIntervalSince1970: 1_000_000)
        #expect(p.due(t)); p.looked(refused: false, t)
        #expect(!p.due(t.addingTimeInterval(1700)) && p.due(t.addingTimeInterval(1800)))
        var waits: [Double] = []; for _ in 0..<4 { p.looked(refused: true, t); waits.append(p.wait) }
        #expect(waits == [3600, 7200, 14400, 14400] && !p.due(t.addingTimeInterval(14000)))
        p.looked(refused: false, t); #expect(p.wait == 1800)
    }
}
