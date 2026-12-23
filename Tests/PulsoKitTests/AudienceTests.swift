import Foundation
import Testing
@testable import PulsoKit

struct AudienceTests {
    @Test func replayedPartsStandOutButTheOpeningDoesNot() {
        var h = (0..<100).map { Audience.Heat(start: Double($0) * 8, end: Double($0 + 1) * 8, value: 0.3 + Double($0 % 3) * 0.02) }
        h[0].value = 1; h[1].value = 0.9; h[48].value = 0.95
        let p = Audience(heat: h).peaks(duration: 800)
        #expect(p.count == 1 && p[0].start == 384 && !p[0].fromChat)
        #expect(Audience(heat: h.map { .init(start: $0.start, end: $0.end, value: 0.5) }).peaks(duration: 800).isEmpty)
    }
    @Test func aBurstInChatPointsAtWhatCameBefore() {
        var c = [Int](repeating: 6, count: 200); for i in 100...104 { c[i] = 40 }
        let a = Audience(chat: c, excited: [Int](repeating: 0, count: 200)), p = a.peaks(duration: 1000)
        #expect(p.count == 1 && abs(p[0].start - 500) <= 5 && p[0].times > 3)
        #expect(a.lift(470, 498, duration: 1000, peaks: p).0 > 0.3 && a.lift(300, 340, duration: 1000, peaks: p).0 == 0)
    }
    @Test func onlyCountsAreReadFromChat() throws {
        let f = FileManager.default.temporaryDirectory.appending(path: "chat-\(UUID()).json"); defer { try? FileManager.default.removeItem(at: f) }
        let l = (1...30).map { #"{"replayChatItemAction": {"actions": [{"addChatItemAction": {"item": {"liveChatTextMessageRenderer": {"message": {"runs": [{"text": "\#($0 % 2 == 0 ? "LMAO what" : "hello there")"}]}, "authorName": {"simpleText": "someone"}}}}}], "videoOffsetTimeMsec": "\#($0 * 1000)"}}"# }
        try (l.joined(separator: "\n") + "\n{\"replayChatItemAction\": {\"act").write(to: f, atomically: true, encoding: .utf8)
        let a = try Audience.read(f, duration: 100)
        #expect(a.chat.reduce(0, +) == 30 && a.excited.reduce(0, +) == 15 && a.chat.count == 7)
        #expect(!(try Pipeline.json(a)).contains("someone"))
    }
    @Test func clipRequestsAreHeard() {
        for t in ["Clip that!", "Chat, clip it.", "Somebody clip that please", "Yo, someone clip"] { #expect(Highlighter.asksForClip(t)) }
        for t in ["I need another clip for this gun", "A paper clip.", "He clipped the wing"] { #expect(!Highlighter.asksForClip(t)) }
    }
    @Test func aDescribedMomentIsFound() {
        let said = ["We are driving to the shop now.", "Then he crashed the red bicycle into a fence.", "That was very loud.", "Now let us cook some rice for dinner."]
        var t = 0.0; let words = said.flatMap { l in l.split(separator: " ").map { w -> Word in defer { t += 1 }; return Word(String(w), t, t + 0.9) } + { t += 20; return [] }() }
        let line = Timeline(sentences: Transcript(locale: "en", engine: "t", words: words).sentences(), signals: Signals(loudness: [], events: []), sight: Sight())
        #expect(Lookup.passages("when he crashes the bicycle", line).first?.text.contains("bicycle") == true)
        #expect(Lookup.passages("the", line).isEmpty)
    }
}
