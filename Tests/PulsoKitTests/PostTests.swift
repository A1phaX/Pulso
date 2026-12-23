import Foundation
import Testing
@testable import PulsoKit

struct PostTests {
    let said = "What would you regret not doing? I would regret not finishing the mission to protect the Amazon rainforest. I have 3 years left."
    @Test func captionsAreAboutWhatIsSaidAndNeverHype() {
        let c = PostWriter.captions("1. What would you regret not doing?\n2. You won't believe this Amazon mission\n3. The speaker talks about the mission\n4. Protect the rainforest in 9 days\n5. \"Would you protect the rainforest?\" #fyp", said: said)
        #expect(c == ["What would you regret not doing?", "Would you protect the rainforest?"])
    }
    @Test func descriptionAlwaysNamesItsSubject() {
        #expect(PostWriter.describe("It shows a lot. What goal are you chasing?", said: said, title: "What Would You Regret?") == "What Would You Regret? What goal are you chasing?")
        #expect(PostWriter.describe("The mission to protect the Amazon rainforest is not finished. What is yours?", said: said, title: "T").hasPrefix("The mission"))
    }
    @Test func hashtagsAreExactFewAndClean() {
        var c = Candidate(id: "1", start: 0, end: 30, category: .interesting, scores: Scores(), reasons: [], excerpt: said, proposedBy: "interview", metadata: ClipMetadata()); c.metadata.hashtags = ["#interesting", "#clips"]
        let t = PostWriter.tags("1. Amazon rainforest\n- change\nBitcoin\n#mission\nviral", c, title: "", recording: "", channel: "The Diary Of A CEO")
        #expect(t == ["#amazonrainforest", "#mission", "#thediaryofaceo", "#podcast"])
        #expect(PostPlace.shorts.tags(t + ["#a1"]).count == 5 && PostPlace.shorts.tags(t).last == "#shorts" && PostPlace.tiktok.tags(t) == t)
    }
}
