import CoreGraphics
import Foundation
import Testing
@testable import PulsoKit

struct InterviewTests {
    func lines(_ l: [(String, Int)], pace: Double = 0.35) -> [Sentence] {
        var t = 0.0, w: [Word] = []
        for (text, voice) in l { for x in text.split(separator: " ") { var k = Word(String(x), t, t + pace * 0.9); k.voice = voice; w.append(k); t += pace }; t += 0.6 }
        return Transcript(locale: "en-US", engine: "test", words: w).sentences()
    }
    @Test func aSponsorBreakIsFoundAndANamedCompanyIsNot() async throws {
        let talk = ("I left Google because I wanted to spend my mornings with my children.", 1)
        let ad = ("This episode is brought to you by Acme. Head to acme dot com slash show and use code SHOW for 20 percent off your first order.", 0)
        let s = lines(Array(repeating: talk, count: 8) + [ad] + Array(repeating: talk, count: 8))
        let found = try await Adverts.find(s, screen: [], duration: s.last!.end, promotes: nil)
        let a = try #require(found.first { $0.kind == .sponsor }), said = s.filter { $0.end > a.start && $0.start < a.end }.map(\.text).joined(separator: " ")
        #expect(found.count == 1 && said.contains("brought to you") && said.contains("first order") && !said.contains("Google"))
        #expect(try await Adverts.find(lines(Array(repeating: talk, count: 12)), screen: [], duration: 200, promotes: nil).isEmpty)
    }
    @Test func theQuestionBecomesTheTitleWhenItStandsAlone() {
        #expect(MetadataWriter.question("The thing that holds us back is fear, so how do we overcome that fear?") == "How Do We Overcome Fear?")
        #expect(MetadataWriter.question("Why is it so important right now?") == nil)
        #expect(MetadataWriter.question("How did that impact you as a man?") == nil || MetadataWriter.question("How did that impact you as a man?")?.contains("That") == true)
        #expect(MetadataWriter.question("I went home.") == nil)
        #expect(MetadataWriter.question("If no, why not?") == nil)
        #expect(MetadataWriter.addressed(["The Speaker Identifies as Many Women", "Who Am I If I Remove Fame and Story?"]).first == "Who Am I If I Remove Fame and Story?")
        #expect(MetadataWriter.addressed(["What Changed to Make the Speaker Happy at Work?"]) == ["What Changed to Make You Happy at Work?"])
        #expect(MetadataWriter.question("What's the first small step to accept growth?") == "What Is the First Small Step to Accept Growth?")
        #expect(MetadataWriter.question("Why would you want to do this interview?") == "Why Would You Want to Do This Interview?")
        #expect(MetadataWriter.question("How are you really doing?") == "How Are You Really Doing?")
        for t in ["Hi, everyone.", "Hello and welcome to the show.", "So welcome back to another episode of this."] { #expect(t.range(of: Passages.greeting, options: [.regularExpression, .caseInsensitive]) != nil) }
        for t in ["I said hi to everyone I met.", "You are welcome to disagree.", "Hey, that hurt me."] { #expect(t.range(of: Passages.greeting, options: [.regularExpression, .caseInsensitive]) == nil) }
        #expect(MetadataWriter.question("do what I mean?") == nil && MetadataWriter.question("would happen, in my life?") == nil)
        #expect(MetadataWriter.question("What are you doing?") == nil)
        #expect(Passages.nodding("I'll let you, um, you know how to use an iPad, right?"))
        #expect(!Passages.nodding("So what do you do when you know you were not right?"))
        #expect(!Passages.nodding("Do you think that they are right?"))
        #expect(MetadataWriter.question("What is it that people struggling with?") == "What Are People Struggling With?")
        #expect(MetadataWriter.question("how, based on your experience there?") == nil)
        #expect(MetadataWriter.question("how'd you go from there, from being that 13 year old to setting off at, what, 17 years old with your Amazon research in Peru?") == nil)
        #expect(MetadataWriter.question("What would you regret not doing?") == "What Would You Regret Not Doing?")
        #expect(MetadataWriter.question("What is the sort of central misunderstanding of the true nature of the Amazon?") == "What Is the Central Misunderstanding of the True Nature of the Amazon?")
        #expect(MetadataWriter.question("What is the mission that you are on and why is it so important right now?")?.contains("Mission") == true)
    }
    @Test func subtitlesStayExactlyWhereTheyArePut() throws {
        let words = "They have always been different streams and different forces".split(separator: " ").enumerated().map { Word(String($1), Double($0) * 0.4, Double($0) * 0.4 + 0.38) }
        let canvas = CGSize(width: 1080, height: 1920)
        var s = try #require(CaptionStyle.preset("Conversation")); s.x = 0.4; s.position = 0.22
        let r = CaptionRenderer(words: words, style: s, canvas: canvas)
        for i in r.blocks.indices { #expect(abs(r.bounds(i).midX - 432) < 2 && abs(r.bounds(i).midY - 1920 * 0.78) < 30) }
        // Pulled into a corner, they stop at the edge of the picture.
        s.x = 1; s.position = 1; let c = CaptionRenderer(words: words, style: s, canvas: canvas)
        for i in c.blocks.indices { #expect(CGRect(origin: .zero, size: canvas).contains(c.bounds(i))) }
        // Narrower means more, shorter lines. Bigger means bigger letters.
        s.x = 0.5; s.position = 0.5; s.width = 0.9; let wide = CaptionRenderer(words: words, style: s, canvas: canvas)
        s.width = 0.35; let narrow = CaptionRenderer(words: words, style: s, canvas: canvas)
        #expect(narrow.blocks.indices.allSatisfy { narrow.bounds($0).width <= 1080 * 0.36 } && wide.blocks.count < narrow.blocks.count)
        #expect(try #require(CaptionStyle.preset("Gaming")).placed(like: s).x == 0.5)
    }
    @Test func aPlaceSurvivesSavingAndOldSettingsStillOpen() throws {
        var s = CaptionStyle.boldPop; let old = try JSONEncoder().encode(s); s.x = 0.3; s.width = 0.5
        #expect(try JSONDecoder().decode(CaptionStyle.self, from: JSONEncoder().encode(s)) == s && JSONDecoder().decode(CaptionStyle.self, from: old).x == nil)
    }
}

struct ConnectionTests {
    @Test func aLostConnectionIsTriedAgainAndARefusalIsNot() async throws {
        #expect(RemoteSource.dropped("Failed to establish a new connection: [Errno 61] Connection refused. Giving up after 10 retries"))
        #expect(!RemoteSource.dropped("Sign in to confirm you're not a bot. Connection reset") && !RemoteSource.dropped("HTTP Error 429: Too Many Requests"))
        var n = 0
        let v = try await RemoteSource.steady([0, 0, 0]) { n += 1; if n < 3 { throw PulsoError("Connection refused") }; return "done" }
        #expect(v == "done" && n == 3)
        n = 0; await #expect(throws: PulsoError.self) { try await RemoteSource.steady([0, 0]) { n += 1; throw PulsoError("HTTP Error 429") } }; #expect(n == 1)
    }
}

struct ZoomTests {
    @Test func zoomKeepsThePictureInsideItsEdgesAndInShape() {
        var i = MediaInfo(); i.width = 1920; i.height = 1080; let size = (width: 1080, height: 1920)
        #expect(ClipRenderer.placed(.init(x: 0.5, y: 0.5), i, size).pieces == nil)
        for z in [0.1, 0.4, 0.8, 1.5, 3, 9] { for (x, y) in [(0.0, 0.0), (0.5, 0.5), (1.0, 1.0)] {
            let p = ClipRenderer.placed(.init(x: x, y: y, zoom: z), i, size).pieces![0]
            #expect(p.from.minX > -0.0001 && p.from.maxX < 1.0001 && p.from.minY > -0.0001 && p.from.maxY < 1.0001 && p.to.maxX < 1.0001 && p.to.maxY < 1.0001)
            // Nothing is stretched.
            #expect(abs((p.from.width * 1920) / (p.from.height * 1080) - (p.to.width * 1080) / (p.to.height * 1920)) < 0.01)
        } }
        let whole = ClipRenderer.placed(.init(x: 0.5, y: 0.5, zoom: 0.01), i, size).pieces![0]
        #expect(abs(whole.from.width - 1) < 0.001 && abs(whole.from.height - 1) < 0.001 && abs(whole.to.width - 1) < 0.001)
    }
}

struct FinePartTests {
    @Test func takesTheSmallestPictureThatIsLargeEnoughAndNeverAnotherShape() {
        func f(_ w: Int, _ h: Int, _ c: String = "vp9", _ p: String = "https") -> FinePart.Format { .init(url: "x", width: w, height: h, fps: 25, vcodec: c, tbr: 1000, protocol: p, http_headers: nil, dynamic_range: "SDR") }
        var i = MediaInfo(); i.width = 1920; i.height = 1080; i.fps = 25
        let all = [f(1920, 1080), f(2560, 1440), f(3840, 2160), f(3840, 2160, "av01.0"), f(2160, 3840), f(7680, 4320, "vp9", "m3u8_native")]
        #expect(FinePart.choose(all, need: 1.78, have: i)?.height == 2160)
        #expect(FinePart.choose(all, need: 1.3, have: i)?.height == 1440)
        #expect(FinePart.choose([f(1920, 1080)], need: 1.78, have: i) == nil)
        #expect(FinePart.choose([f(2560, 1440)], need: 1.78, have: i)?.height == 1440)
    }
}
