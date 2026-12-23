import Testing
@testable import PulsoKit

struct TitleGrammarTests {
    @Test func onePersonShouts() {
        #expect(MetadataWriter.agree("JollyZ Shout, 'No, You Fat Chug!'", "JollyZ") == "JollyZ Shouts, 'No, You Fat Chug!'")
        #expect(MetadataWriter.agree("JollyZ Try to Hide", "JollyZ") == "JollyZ Tries to Hide" && MetadataWriter.agree("JollyZ play hide and seek", "JollyZ") == "JollyZ plays hide and seek")
        for t in ["JollyZ Loses at Hide and Seek", "Why Does JollyZ Run?", "IShowSpeed Face Reveal"] { #expect(MetadataWriter.agree(t, t.hasPrefix("I") ? "IShowSpeed" : "JollyZ") == t) }
        #expect(MetadataWriter.agree("JollyZ Go Home", nil) == "JollyZ Go Home")
    }
    @Test func onlySpeakersAreQuoted() {
        #expect(MetadataWriter.misquotes("JollyZ Tries, 'I Have Them Stop, Bro'") && !MetadataWriter.misquotes("JollyZ Shouts, 'No!'") && !MetadataWriter.misquotes("JollyZ Hides, Then Runs"))
    }
    @Test func namesNobodyAsTheShooterWithoutProof() {
        #expect(MetadataWriter.assaults("JollyZ Shot by Figure in Hallway", "No, you got shot. Oh my god"))
        #expect(!MetadataWriter.assaults("JollyZ Shot by a Friend", "I got shot by my own friend"))
        #expect(MetadataWriter.assaults("JollyZ Sprints Toward Corner, Gets Blocked", "sprint, sprint, go"))
    }
    @Test func fileNamesAreNotTitles() {
        for t in ["Youtube-nWMEr3rL9_0-1080, part 2", "2026-12-23 14-33-10", "Screen Recording 2026-12-23 at 05.10.11", "VID_20261223_1011", "IMG_4410", "Replay 2026-12-23 14-33"] { #expect(Pipeline.spoken(t) == "", "\(t)") }
        for t in ["PROP HUNT FUNNY MOMENTS!! (Black Ops 6 Prop Hunt Gameplay)", "24 Hour LiveStream Highlights", "Video games changed my life", "Recording a hit song", "iShowSpeed vs World's Most Athletic Robots.."] { #expect(Pipeline.spoken(t) == t, "\(t)") }
        #expect(Pipeline.spoken("Morning stream, part 3") == "Morning stream")
    }
    @Test func instructionsAreNotPeople() {
        #expect(MetadataWriter.people("Established facts, Mert and JollyZ") == ["Mert", "JollyZ"] && MetadataWriter.echoes("Established Facts Loses at Prop Hunt") && !MetadataWriter.echoes("What He Said on Screen") && !MetadataWriter.echoes("JollyZ Loses at Hide and Seek"))
    }
    @Test func aTitleSaysMoreThanThatPeopleReacted() {
        for t in ["People Laugh and Cheer", "The Crowd Cheers", "Everyone Laughs, Claps and Cheers!", "Someone Shouts Loudly", "IShowSpeed Celebrates, Slim Watches, And... Something Shifts"] { #expect(MetadataWriter.isEmpty(t), "\(t)") }
        for t in ["People Laugh at the Robot", "The Crowd Cheers as IShowSpeed Wins", "IShowSpeed Laughs", "People Cheer for a Robot"] { #expect(!MetadataWriter.isEmpty(t), "\(t)") }
    }
    @Test func aTitleTakesNothingFromOtherClips() {
        let used = ["IShowSpeed Asks If They Can Do Push Ups", "IShowSpeed Beats a Robot in Ping Pong"], own = "IShowSpeed celebrates a birthday. You did it. Happy birthday, Slim"
        #expect(MetadataWriter.borrows("Did Slim Really Do the Push Ups?", from: used, own: own) && MetadataWriter.borrows("push ups", from: used, own: own))
        #expect(!MetadataWriter.borrows("IShowSpeed Celebrates Slim's Birthday", from: used, own: own) && !MetadataWriter.borrows("IShowSpeed Asks Slim to Dance", from: used, own: own))
        #expect(!MetadataWriter.borrows("IShowSpeed Loses to the Robot", from: used, own: "The robot wins against IShowSpeed"))
    }
    @Test func recordsAndViewersAreNotMadeUp() {
        #expect(MetadataWriter.boasts("Did Slim Really Break the Record?", "You did it") && !MetadataWriter.boasts("He Breaks the World Record", "That is a new record!") && !MetadataWriter.boasts("A Record Player from 1950", "music"))
        #expect(MetadataWriter.castsChat("Chat Says They Can't Beat It") && !MetadataWriter.castsChat("IShowSpeed Asks His Chat for Help") && !MetadataWriter.castsChat("A Chat About Money"))
    }
}
