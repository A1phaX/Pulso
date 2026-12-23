import Testing
@testable import PulsoKit

struct VoiceTests {
    let turns = [Turn(who: 0, start: 0, end: 2), Turn(who: 1, start: 2.2, end: 9), Turn(who: 0, start: 9.2, end: 10)]
    @Test func mainSpeakerComesFirst() { #expect(Voices.ranked(turns).map(\.who) == [1, 0, 1]) }
    @Test func wordsGetTheirSpeaker() {
        let w = Voices.mark([Word("So", 0.1, 0.4), Word("why?", 0.5, 1.9), Word("Because", 2.3, 3), Word("I", 3.1, 3.2), Word("can.", 3.3, 4), Word("Right.", 9.3, 9.8)], turns)
        #expect(w.map(\.voice) == [0, 0, 1, 1, 1, 0])
        for b in CaptionLayout.blocks(w, style: ExportSettings().style) { #expect(Set(b.words.map(\.voice)).count == 1) }
    }
    @Test func aSlipInsideASentenceIsMended() {
        let t = [Turn(who: 0, start: 0, end: 1), Turn(who: 1, start: 1, end: 1.3), Turn(who: 0, start: 1.3, end: 3)]
        #expect(Voices.mark([Word("one", 0, 0.9), Word("two", 1, 1.3), Word("three", 1.4, 2)], t).map(\.voice) == [0, 0, 0])
        // An answer between two sentences stays with the one who gave it.
        #expect(Voices.mark([Word("Really?", 0, 0.9), Word("Yes.", 1, 1.3), Word("Wow.", 1.4, 2)], t).map(\.voice) == [0, 1, 0])
    }
    @Test func oneVoiceNeedsNoColours() { #expect(Voices.mark([Word("hi", 0, 1)], [Turn(who: 0, start: 0, end: 1)])[0].voice == nil && Voices.tint(0) == nil && Voices.tint(1) != nil) }
    @Test func straySignsGo() { #expect(Word("+and", 0, 1).readable.text == "and" && Word("+44", 0, 1).readable.text == "+44" && Word("C++", 0, 1).readable.text == "C++") }
}
