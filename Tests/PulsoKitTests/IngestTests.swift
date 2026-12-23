import Testing
@testable import PulsoKit
@Suite struct Ingest {
    @Test func recognisesLinks() {
        #expect(RemoteSource.isLink("https://youtu.be/abc?si=x")); #expect(!RemoteSource.isLink("/Users/me/a.mp4")); #expect(!RemoteSource.isLink("file:///a.mp4")); #expect(!RemoteSource.isLink("--exec"))
    }
    @Test func explainsFailures() {
        #expect(RemoteSource.explain(PulsoError("yt-dlp failed: ERROR: Private video. Sign in")).message.contains("permission"))
        #expect(RemoteSource.explain(PulsoError("yt-dlp failed: ERROR: This video is DRM protected")).message.contains("copy-protected"))
    }
}
