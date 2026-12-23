import Foundation
import Testing
@testable import PulsoKit

struct PostStoryTests {
    @Test func aThreadCopiedFromItsPage() {
        let s = PostStory.read("""
        r/AskReddit
        •
        19 hr. ago
        quiet_lamp

        NSFW
        What sound at night still makes you nervous?
        Upvote
        10.1K

        Downvote

        4.2K
        Go to comments

        Share
        u/north_pier avatar
        north_pier
        •
        18h ago
        A tap that drips only when I lie down.

        I have changed it twice.
        Upvote
        1.2K

        Downvote

        Reply

        Award

        Share

        OldKettle_22
        •
        2 days ago
        Footsteps upstairs. I live on the top floor.
        """)
        #expect(s.community == "r/AskReddit" && s.author == "quiet_lamp" && s.age == "19h" && s.adult)
        #expect(s.title == "What sound at night still makes you nervous?" && s.votes == "10.1K" && s.comments == "4.2K")
        #expect(s.cards.map(\.author) == ["north_pier", "OldKettle_22"] && s.cards.map(\.age) == ["18h", "2d"])
        #expect(s.cards[0].text == "A tap that drips only when I lie down.\n\nI have changed it twice." && s.cards[1].text == "Footsteps upstairs. I live on the top floor.")
    }
    @Test func plainTextGetsNothingAdded() {
        let s = PostStory.read("What is your best small habit?\n\nI walk before work.\n\nI write one line a day.")
        #expect(s.community == nil && s.author == nil && s.votes == nil && s.comments == nil && !s.adult)
        #expect(s.cards.map(\.text) == ["I walk before work.", "I write one line a day."] && s.cards.allSatisfy { $0.author == nil && $0.age == nil })
    }
    @Test func aShortAnswerIsNotTakenForAName() {
        let s = PostStory.read("Worst smell?\nu/a_b • 3h\nCabbage\n\nBoiled for hours.\nu/c_d\nPaint")
        #expect(s.cards.map(\.text) == ["Cabbage\n\nBoiled for hours.", "Paint"] && s.cards.map(\.author) == ["a_b", "c_d"])
    }
    @Test func aLongStoryKeepsEveryWordAndEndsOnSentences() {
        let one = "The lift stopped between two floors and nobody answered the bell. ", text = (0..<60).map { "\($0) " + one }.joined()
        let s = PostStory.read("The lift\n\n" + text, .tale), f = StoryCards.font(43), p = StoryCards.split(s.cards[0].text, 1074, f, 54, most: 16)
        #expect(s.cards.count == 1 && p.count > 3)
        #expect(p.joined(separator: " ").split(whereSeparator: \.isWhitespace) == text.split(whereSeparator: \.isWhitespace))
        #expect(p.allSatisfy { $0.hasSuffix(".") })
    }
    @Test func picturesHaveTheRightSizes() {
        let s = PostStory.read("A question?\n\nOne answer.\n\nAnother answer."); var l = StoryLook()
        let c = StoryCards.images(s, l); #expect(c.count == 3 && c.allSatisfy { $0.width == 1170 && $0.height < 400 })
        l.shape = .tall; #expect(StoryCards.images(s, l).allSatisfy { $0.width == 1080 && $0.height == 1920 })
        l.shape = .portrait; #expect(StoryCards.images(s, l).allSatisfy { $0.width == 1080 && $0.height == 1350 })
    }
}
