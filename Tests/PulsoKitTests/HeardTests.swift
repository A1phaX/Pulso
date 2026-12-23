import Testing
@testable import PulsoKit

@Suite struct HeardTests {
    func say(_ s: String, _ locale: String = "en_US") -> Transcript {
        var w: [Word] = []
        for p in s.split(separator: " ") { let t = Double(w.count) * 0.4; w.append(Word(String(p), t, t + 0.3, confidence: 0.9)) }
        return Transcript(locale: locale, engine: "test", words: w)
    }
    func text(_ t: Transcript) -> String { t.words.map(\.text).joined(separator: " ") }

    @Test func aStreamersViewersAreNotAPersonCalledChad() {
        let t = say("Chad, I can't beat it. Yo, Chad, should I play? But, Chad, we don't have time. Chat, look.").readingChat(known: "irl stream in China IShowSpeed", live: false)
        #expect(text(t) == "Chat, I can't beat it. Yo, chat, should I play? But, chat, we don't have time. Chat, look.")
        #expect(t.chatRead && text(t.readingChat(known: "", live: true)) == text(t))
    }
    @Test func aRealChadKeepsTheirName() {
        let s = "Chad, look at this. Chat, that is Chad, bro."
        #expect(text(say(s).readingChat(known: "Racing Chad for $1,000", live: true)) == s) // named by the video itself
        let about = "I met Chad yesterday and Chad said hello. Then Chad left. Chat, wow."
        #expect(text(say(about).readingChat(known: "stream", live: true)) == about) // spoken about, not spoken to
        let alone = "Chad, come here. Chad, sit down."
        #expect(text(say(alone).readingChat(known: "Family dinner", live: false)) == alone) // no stream and no chat heard
        #expect(text(say("Chad, komm her.", "de_DE").readingChat(known: "", live: true)) == "Chad, komm her.")
    }
    @Test func guessedLinesAreNotShown() {
        func line(_ s: String, _ c: Double) -> [Word] { s.split(separator: " ").map { Word(String($0), 0, 1, confidence: c) } }
        #expect(CaptionLayout.isGuess(line("Worship, tortillas,", 0.1)) && CaptionLayout.isGuess(line("Husband in the", 0.15)))
        #expect(!CaptionLayout.isGuess(line("Oh, no, no!", 0.1)) && !CaptionLayout.isGuess(line("I won it.", 0.5)) && !CaptionLayout.isGuess([]))
    }
    @Test func theModelIsToldWhoChatIs() {
        let a = Timeline(sentences: say("Chat, I can't beat it. Come on now, let us go again.").sentences(), signals: Signals(loudness: [], events: []), sight: Sight())
        #expect(a.before(0).contains { $0.contains("people watching the stream") })
        let b = Timeline(sentences: say("We had a good chat about it. I used chat GPT for that.").sentences(), signals: Signals(loudness: [], events: []), sight: Sight())
        #expect(!b.before(0).contains { $0.contains("people watching the stream") })
    }
}
