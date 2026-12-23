import Foundation
import Testing
@testable import PulsoKit

struct GameTests {
    func shown(_ t: String, _ at: Double, _ size: Double = 0.1) -> ScreenText { ScreenText(start: at, end: at + 2, text: t, size: size) }
    @Test func titlesNameTheGame() {
        #expect(Game.named(in: "I ROBBED THE BANK in GTA 5 RP!") == .gta)
        #expect(Game.named(in: "PROP HUNT FUNNY MOMENTS!! (Black Ops 6 Prop Hunt Gameplay)") == .cod)
        #expect(Game.named(in: "Cooking cod with grandma's trust") == .cod) // a known weak spot: only harmless because events also need the game's words
        #expect(Game.named(in: "Coach To The World's Best CEOs") == nil)
    }
    @Test func gtaMessagesAreEvents() {
        let e = Game.gta.events([shown("WASTED", 10), shown("WASTED", 12), shown("MISSION PASSED!", 60), shown("RESPECT +", 61), shown("wasted my whole day", 80), shown("wasted", 90, 0.02), shown("WASTED", 120)])
        #expect(e.map(\.what) == ["Wasted", "Mission passed", "Respect earned", "Wasted"])
        #expect(e.map(\.side) == [.bad, .good, .good, .bad])
    }
    @Test func theLongerMessageWins() {
        #expect(Game.souls.events([shown("GREAT ENEMY FELLED", 5)]).map(\.what) == ["Great enemy felled"])
        #expect(Game.valorant.events([shown("ACE", 5)]).first?.what == "An ace" && Game.valorant.events([shown("PLACE", 5)]).isEmpty)
    }
    @Test func postsKeepToEachPlatform() {
        var m = ClipMetadata(); m.description = String(repeating: "A long story about the stream. ", count: 200); m.hashtags = ["#gta", "#GTA", "#a1", "#b2", "#c3", "#d4", "#e5"]
        for p in PostPlace.allCases {
            let x = p.post(m, title: String(repeating: "Title ", count: 40), credit: "Credit line")
            #expect(x.text.count <= p.limit && x.text.hasSuffix("Credit line") && x.text.filter { $0 == "#" }.count <= 5)
            #expect((x.title != nil) == (p == .shorts) && (x.title?.count ?? 0) <= 100)
        }
        #expect(PostPlace.shorts.post(m, title: "T", credit: nil).text.contains("#shorts"))
    }
}
