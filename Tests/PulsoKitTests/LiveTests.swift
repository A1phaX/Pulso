import Testing
@testable import PulsoKit

struct LiveTests {
    let l = Live()
    @Test func waitsForAWholePart() {
        #expect(l.next(done: 0, recorded: 590, ended: false) == nil && l.next(done: 0, recorded: 604, ended: false) == 0...600)
        #expect(l.next(done: 600, recorded: 1204, ended: false) == 540...1200)
    }
    @Test func finishesWhatIsLeft() {
        #expect(l.next(done: 600, recorded: 700, ended: true) == 540...700 && l.next(done: 600, recorded: 620, ended: true) == nil && l.next(done: 0, recorded: 0, ended: true) == nil)
    }
    @Test func theBorderIsNotClippedTwice() {
        #expect(Live.repeats(545...590, [550...595]) && !Live.repeats(590...640, [550...595]) && !Live.repeats(545...590, []))
    }
    @Test func aGameIsKnownByItsScreen() {
        #expect(Highlighter.showsGame(["YOU ARE ELIMINATED", "Killed by Ben", "KILLED BY Ann"]) && Highlighter.showsGame(["LOBBY", "lobby 3/4"], about: "Stealth gameplay moments"))
        #expect(!Highlighter.showsGame(["He was killed in 1974", "Stephen King is an author"], about: "An interview about rejection") && !Highlighter.showsGame([], about: "A talk about the gaming business"))
    }
}
