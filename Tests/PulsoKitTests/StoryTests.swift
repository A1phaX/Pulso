import CoreGraphics
import Foundation
import Testing
@testable import PulsoKit

@Suite struct Titles {
    let robots = Story(who: "iShowSpeed, Robots", setup: "A strength test", event: "They compete", ending: "The screen shows defeat")
    @Test func aRivalsDefeatIsAWin() {
        let lost = Outcome(lost: true)
        #expect(!MetadataWriter.agrees("The robots lose to everyone", hero: "iShowSpeed", rivals: "Robots", with: lost))
        #expect(MetadataWriter.agrees("Robots beat him in strength", hero: "iShowSpeed", rivals: "Robots", with: lost))
        #expect(!MetadataWriter.agrees("iShowSpeed beats the robots", hero: "iShowSpeed", rivals: "Robots", with: lost))
        #expect(MetadataWriter.agrees("Can iShowSpeed beat the robots?", hero: "iShowSpeed", rivals: "Robots", with: lost))
    }
    @Test(arguments: ["iShowSpeed is defeated and the robot wins.", "iShowSpeed is defeated and loses to the robots.", "iShowSpeed's repeated admission of defeat to robots creates humor and embarrassment.", "iShowSpeed was beaten in football."])
    func plainWaysOfSayingHeLostAreUnderstood(_ t: String) { // all true, all wrongly dropped in the second run
        #expect(MetadataWriter.honest(t, robots, Outcome(lost: true)) == t); #expect(MetadataWriter.honest(t, robots, Outcome(won: true)).isEmpty)
    }
    @Test func beatingSomeoneIsStillAWin() {
        #expect(MetadataWriter.claim("iShowSpeed defeated the robots", hero: "iShowSpeed", rivals: "Robots")?.won == true)
        #expect(MetadataWriter.claim("iShowSpeed beats the robots in speed", hero: "iShowSpeed", rivals: "Robots")?.won == true)
    }
    @Test func reversedSentencesAreDropped() {
        #expect(MetadataWriter.honest("iShowSpeed takes a strength test. iShowSpeed thinks he's ready, but the robots lose.", robots, Outcome(lost: true)) == "iShowSpeed takes a strength test.")
    }
    @Test func aManInARedShirtGetsHisName() {
        #expect(MetadataWriter.naming("The man in the red shirt beats the robots", "iShowSpeed") == "iShowSpeed beats the robots")
        #expect(MetadataWriter.naming("The man in the red shirt beats the robots", nil).contains("man"))
    }
    @Test(arguments: ["Funny Moment", "Crazy Reaction", "Best Stream Moment", "Amazing Gameplay", "What Happens Next"]) func genericTitlesAreRefused(_ t: String) { #expect(MetadataWriter.isVague(t)) }
    @Test func specificTitlesAreNot() { #expect(!MetadataWriter.isVague("He Thought the Boss Was Already Dead")) }
    @Test func shapesAreToldApart() {
        #expect(["“I lost”", "Can he win?", "When Nova wins", "He thought he won", "Nova wins"].map(MetadataWriter.shape) == ["quote", "question", "when", "belief", "statement"])
    }
}

@Suite struct WhatIsEstablished {
    @Test func namesAndExplanationsReachTheStory() throws {
        // A challenge explained at 0:00, then a clip more than 40 seconds later that only shows people straining.
        var t = 0.0, all: [Sentence] = []
        for x in ["And now it's time for some strength.", "This robot can pull a whole truck away.", "It has to pull that truck away from me."] + Array(repeating: "Come on, pull harder than that, big man.", count: 25) { let w = speak(x, from: t); t = w.last!.end + 0.3; all.append(Sentence(words: w)) }
        var line = Timeline(sentences: all, signals: quiet, sight: Sight(texts: [ScreenText(start: 78, end: 80, text: "SPEED LOSES", size: 0.2)]), recording: "iShowSpeed vs Robots"); line.channel = "IShowSpeed"
        #expect(line.hero == "iShowSpeed"); #expect(line.before(70).contains { $0.contains("pull a whole truck") })
        #expect(line.facts(70, 85).lines.contains { $0.contains("iShowSpeed LOSES") }); #expect(line.facts(70, 85).outcome == Outcome(lost: true))
    }
    @Test func theSameNameIsNotSaidTwice() { #expect(MetadataWriter.naming("iShowSpeed and the man in the red shirt compete", "iShowSpeed") == "iShowSpeed compete") }
}

@Suite struct WholeEvents {
    /// The race from the test stream: rules, a long wordless race, then the result.
    static let race: [Sentence] = [("I know I had to do race.", 402.0), ("Same rule as always.", 405), ("First to the finish line wins.", 407), ("Y'all ready?", 409.3), ("Let's go.", 410.4), ("I didn't beat the robots into other challenges.", 449), ("We did it!", 456), ("I beat the robots' speed, baby.", 461), ("Let's go, bro.", 478), ("Hey, man, can you say like this up?", 482), ("Like yourself.", 485)].map { Sentence(words: speak($0.0, from: $0.1, each: 0.3)) }
    @Test func aWinIncludesTheRace() throws {
        let i = try #require(Highlighter(preferences: .init(), model: nil).attemptStart(458, before: 5...7, 0...10, Self.race))
        #expect((1...3).contains(i))
    }
    @Test func aLongCelebrationDoesNotPushOutTheRace() throws {
        let s = [("First to the finish line wins.", 409.0), ("Y'all ready?", 413), ("Let's go.", 414.4), ("What I did be to the speed.", 453), ("We did it!", 459), ("Let's go!", 462.4), ("I beat the robots' speed, baby.", 466), ("I beat the robots in speed.", 476), ("We did it.", 482)].map { Sentence(words: speak($0.0, from: $0.1, each: 0.25)) }
        let h = Highlighter(preferences: .init(), model: nil), r = try #require(h.attempt(458, 3...8, 0...8, s))
        #expect(r.lowerBound <= 2 && r.upperBound >= 4 && s[r.upperBound].end - s[r.lowerBound].start <= h.preferences.flexMaximum)
    }
    @Test func onlyLongQuietStretchesAreShortened() {
        let words = [Word("Go", 415, 415.5), Word("I", 450.6, 451), Word("won", 455, 455.4)], keep = [425.0...428.4]
        let cuts = Tighten.cuts(start: 414, end: 458, words: words, keep: keep, opening: 3.5)
        #expect(!cuts.isEmpty && cuts.allSatisfy { $0.lowerBound >= 417.5 && $0.upperBound <= 448.1 && $0.upperBound - $0.lowerBound <= 4.01 && !$0.overlaps(425.01...428.39) })
        #expect(zip(cuts, cuts.dropFirst()).allSatisfy { $1.lowerBound - $0.upperBound >= 1.99 }) // the action stays visible in between
        #expect(Tighten.cuts(start: 450, end: 458, words: words, keep: [], opening: 1).isEmpty)
    }
    @Test func timeRunsBothWaysAroundWhatIsLeftOut() {
        let info = MediaInfo(duration: 100, width: 1920, height: 1080, fps: 30, videoCodec: "h264", audioCodec: "aac")
        let j = RenderJob(source: URL(fileURLWithPath: "/x"), info: info, start: 10, end: 40, words: [], settings: ExportSettings(), skips: [15...19, 25...29])
        #expect(abs(j.duration - 22) < 0.01)
        for t in [12.0, 20, 24, 30, 39] { #expect(abs(j.sourceTime(j.clipTime(t)) - t) < 0.04) }
        #expect(abs(j.clipTime(17) - 5) < 0.01 && abs((j.resume(16) ?? 0) - 19) < 0.01 && j.resume(20) == nil)
    }
    @Test func comparisonsNobodyMadeAreRefused() {
        #expect(MetadataWriter.measures("iShowSpeed Jumps Again, Robot's Jump Shorter", "Man, I can't beat this."))
        #expect(!MetadataWriter.measures("Is iShowSpeed Faster Than a Robot?", "") && !MetadataWriter.measures("The Robot Is Stronger", "he is stronger than me") && !MetadataWriter.measures("He Can No Longer Win", ""))
        #expect(MetadataWriter.measured("iShowSpeed jumps again, but the robot's jump is shorter. iShowSpeed loses to the robot.", "") == "iShowSpeed jumps again. iShowSpeed loses to the robot.")
    }
    @Test func slangIsNotAnEmergency() {
        let talk = "Yes! We won! It's on fire. Come on, bro."
        #expect(MetadataWriter.alarms("How Does a Robot Catch Fire in a Fight?", talk) && MetadataWriter.alarms("Robot Bursts Into Flames During Round 1", talk))
        #expect(!MetadataWriter.alarms("How Does a Robot Catch Fire in a Fight?", talk + " Get the fire extinguisher!") && !MetadataWriter.alarms("\u{201C}It's on Fire\u{201D}", talk) && !MetadataWriter.alarms("Robot Opens Fire", talk))
        #expect(MetadataWriter.sober("A robot is lifted. It appears to be on fire.", talk) == "A robot is lifted.")
        #expect(MetadataWriter.sober("A robot is lifted by a person and appears to be on fire.", talk) == "A robot is lifted by a person.")
        #expect(MetadataWriter.sober("iShowSpeed and the robot are involved in a surprising fire incident.", talk).isEmpty)
        #expect(MetadataWriter.once("He runs fast. He wins. He runs fast.") == "He runs fast. He wins.")
        #expect(!MetadataWriter.solid("3s SAID: hi\n4s SEEN: a robot on fire", []).contains("robot"))
    }
    @Test func aProvenResultMakesAPlainTitle() {
        let rec = "iShowSpeed vs World's Most Athletic Robots", seen = "SEEN: a black pickup truck in a garage"
        #expect(MetadataWriter.result("iShowSpeed", rival: " the robot", activity: "truck pull", Outcome(lost: true), recording: rec, known: seen) == "iShowSpeed Loses to a robot at truck pull")
        #expect(MetadataWriter.result("iShowSpeed", rival: "truck", activity: "truck pull", Outcome(won: true), recording: rec, known: seen) == "iShowSpeed Wins at truck pull")
        #expect(MetadataWriter.result("iShowSpeed", rival: "robot", activity: "chess", Outcome(lost: true), recording: rec, known: seen) == nil) // nothing in the clip shows chess
        #expect(MetadataWriter.result("iShowSpeed", rival: "robot", activity: "truck pull", Outcome(), recording: rec, known: seen) == "iShowSpeed Takes On a robot at truck pull" && MetadataWriter.result("iShowSpeed", rival: "robot", activity: "none", Outcome(won: true), recording: rec, known: seen) == nil)
        #expect(MetadataWriter.result("iShowSpeed", rival: "robot", activity: "Strongest", Outcome(lost: true), recording: rec, known: "") == "iShowSpeed Loses to a robot in a strength contest")
        #expect(MetadataWriter.people("iShowSpeed and robots") == ["iShowSpeed", "robots"] && MetadataWriter.people("Ann, Bo, and Cy") == ["Ann", "Bo", "Cy"])
        let names = Set(Timeline.words(rec))
        #expect(!MetadataWriter.alike("iShowSpeed Loses to a Robot at Truck Pull", "iShowSpeed Loses to Robot at Long Jump", names: names) && !MetadataWriter.alike("iShowSpeed and the Robot Tie at Long Jump", "iShowSpeed Loses to Robot at Long Jump", names: names))
        #expect(MetadataWriter.alike("iShowSpeed Loses at Long Jump", "iShowSpeed Loses to Robot at Long Jump", names: names))
    }
    @Test func killsTheGameAnnouncesAreFacts() {
        let t = [ScreenText(start: 10, end: 12, text: "DOUBLE KILL", size: 0.03), ScreenText(start: 13, end: 14, text: "+100 TRIPLE KILL", size: 0.03), ScreenText(start: 15, end: 16, text: "BUZZ KILL", size: 0.03), ScreenText(start: 90, end: 92, text: "QUAD KILL", size: 0.03)]
        let line = Timeline(sentences: [Sentence(words: speak("Oh my god, no way.", from: 13, each: 0.25))], signals: quiet, sight: Sight(texts: t), recording: "")
        #expect(line.feats(0, 40) == ["Triple Kill", "Double Kill"] && line.facts(0, 40).lines.contains("The game announces: Triple Kill"))
        #expect(MetadataWriter.isEmpty("ItsMacau Plays 24-hour Call of Duty") && !MetadataWriter.isEmpty("He Plays Dead to Win"))
    }
    @Test func attacksNobodyMentionsAreRefused() {
        let said = "0s SAID: Let's go. Last one. ON SCREEN: ROBOT"
        #expect(MetadataWriter.assaults("A Robot Charges at iShowSpeed", said) && MetadataWriter.assaults("Does iShowSpeed Dodge the Robot?", said) && MetadataWriter.assaults("A Robot Sprints Toward iShowSpeed", said))
        #expect(!MetadataWriter.assaults("iShowSpeed Sprints Past Robots", said) && !MetadataWriter.assaults("A Dog Chases the Mailman", said + " It's chasing me!"))
    }
    @Test func labelsAreNotShouted() {
        #expect(MetadataWriter.headline("he lost 1st place") == "He Lost 1st Place")
        #expect(MetadataWriter.result("ItsMacau", rival: "", activity: "live stream", Outcome(won: true), recording: "24 Hour LiveStream", known: "live stream") == nil)
        #expect(MetadataWriter.naming("iShowSpeed LOSES to Robot", "iShowSpeed") == "iShowSpeed loses to Robot" && MetadataWriter.naming("GTA is hard", nil) == "GTA is hard")
        #expect(MetadataWriter.headline(MetadataWriter.naming("iShowSpeed LOSES to Robot", nil)) == "iShowSpeed Loses to Robot")
    }
    @Test func aFightIsCalledAFight() {
        let s = [Sentence(words: speak("And now it's time for some real strength.", from: 316.7, each: 0.25)), Sentence(words: speak("Yes! We won!", from: 389, each: 0.25))]
        let line = Timeline(sentences: s, signals: quiet, sight: Sight(texts: [ScreenText(start: 336, end: 338, text: "FIGHT!", size: 0.3)]), recording: "")
        #expect(line.before(335).contains { $0.contains("fight match") } && !line.before(200).contains { $0.contains("fight match") })
    }
    @Test func aBusySiteIsNotCalledPrivate() {
        #expect(RemoteSource.explain(PulsoError("ERROR: Sign in to confirm you\u{2019}re not a bot. Use --cookies")).message.contains("limiting downloads"))
        #expect(RemoteSource.explain(PulsoError("Failed to establish a new connection: [Errno 61] Connection refused")).message.contains("internet connection"))
        #expect(RemoteSource.explain(PulsoError("ERROR: Private video. Sign in if you've been granted access")).message.contains("permission"))
    }
    @Test func aResultOnScreenNeedsNoSecondOpinion() { // "Why Does iShowSpeed Bend" once beat this
        let story = Story(who: "iShowSpeed", event: "iShowSpeed pulls a truck against a robot.")
        #expect(MetadataWriter.proven("iShowSpeed Loses to Robot at Strongest", story, Outcome(lost: true)))
        #expect(!MetadataWriter.proven("iShowSpeed Loses to Robot at Strongest", story, Outcome()) && !MetadataWriter.proven("iShowSpeed Beats a Robot", story, Outcome(lost: true)))
        #expect(!MetadataWriter.proven("Why Does iShowSpeed Bend When Robot Stands?", story, Outcome(lost: true)))
    }
    @Test func titlesDoNotSwear() {
        #expect(MetadataWriter.clean("Where'd that fucking drone come from, bro") == "Where'd that drone come from, bro")
        #expect(MetadataWriter.swears("\u{201C}All the Bitches Get at Me\u{201D}") && !MetadataWriter.swears("Jax Passes the Assassin's Class at Dickens Hall"))
    }
    @Test func halfALabelIsRemoved() {
        #expect(MetadataWriter.tidy("iShowSpeed Loses to Robot at Strongest") == "iShowSpeed Loses to Robot" && MetadataWriter.tidy("Who Is the Fastest in the West?") == "Who Is the Fastest in the West?")
    }
    @Test func playingAGameIsNotATitle() {
        #expect(MetadataWriter.isEmpty("Jax Plays Game While Questioning Drone") && MetadataWriter.isEmpty("Jax Plays Game, Hears 'LOW VOLTAGE'") && !MetadataWriter.isEmpty("Jax Wins 6 to 1"))
    }
    @Test func aKnockoutCounts() {
        #expect(Timeline.isResult("KO") && Timeline.isResult("K O") && !Timeline.isResult("Tokyo"))
        #expect(Timeline.telling([ScreenText(start: 1, end: 3, text: "KO", size: 0.3)], recording: "").count == 1)
    }
    @Test func theBoutStartsAtFight() {
        let s = [("And now it's time for some real strength.", 316.7), ("Whoo!", 387.1), ("Yes! We won!", 389.0)].map { Sentence(words: speak($0.0, from: $0.1, each: 0.25)) }
        let line = Timeline(sentences: s, signals: quiet, sight: Sight(texts: [ScreenText(start: 336, end: 338, text: "FIGHT!", size: 0.3)]), recording: "")
        #expect(abs(Highlighter(preferences: .init(), model: nil).actionStart(387, 392, 1...2, s, line, story: nil) - 335) < 0.1)
    }
    @Test func theOutroIsLeftOut() { #expect(Highlighter.beforeOutro(0...10, Self.race) == 8); #expect(Highlighter.beforeOutro(0...7, Self.race) == 7) }
    @Test func aClipStopsBeforeTheAdvert() {
        let s = [("Man, I can't beat this.", 90.0), ("Good.", 105.0), ("Oh, nice to see you here.", 112.8), ("Don't forget to go to balloon.com.", 114.8), ("Next one.", 118.0)].map { Sentence(words: speak($0.0, from: $0.1, each: 0.25)) }
        #expect(Highlighter.beforeAdvert(0...0, s) == 1); #expect(Highlighter.beforeAdvert(3...3, s) == 4)
        #expect(Highlighter.beforeAdvert(0...0, Array(s.prefix(3))) == 2)
    }
    @Test func askingForLikesIsNotAMoment() {
        let s = [("I beat the robots in speed.", 475.0), ("We did it.", 482.0), ("Hey, man, can you say like this up?", 483.2), ("Like yourself.", 488.8)].map { Sentence(words: speak($0.0, from: $0.1, each: 0.25)) }
        #expect(Highlighter.withoutAdvert(2...2, s) == nil); #expect(Highlighter.withoutAdvert(2...3, s) == nil)
        #expect(Highlighter.withoutAdvert(0...2, s) == 0...1); #expect(Highlighter.withoutAdvert(0...1, s) == 0...1)
    }
    @Test func aSignPartlyOutOfViewIsNotAName() {
        let isWord: (String) -> Bool = { ["robot", "robotics", "fight"].contains($0) }
        #expect(Timeline.isCutOff("FISTAR ROBOTI", ["robotics", "fistar"], isWord: isWord)); #expect(!Timeline.isCutOff("ROBOT", ["robotics"], isWord: isWord))
        #expect(!Timeline.isCutOff("FISTAR", ["fistar", "robotics"], isWord: isWord))
        let signs = ["FISTAR ROBOTI", "ROBOTICS"].enumerated().map { ScreenText(start: Double($0.offset) * 5 + 1, end: Double($0.offset) * 5 + 3, text: $0.element, size: 0.1) }
        #expect(!Timeline.telling(signs, recording: "").contains { $0.text == "FISTAR ROBOTI" })
    }
    @Test func misreadLabelsAreNotNames() {
        #expect(["nerI", "aénien", "GORIen+50"].allSatisfy { Timeline.isGarbled($0, []) }); #expect(["PENALTY KICKS", "Round 1", "SPEED LOSES", "LONG JUMP", "iShowSpeed"].allSatisfy { !Timeline.isGarbled($0, ["ishowspeed"]) })
    }
    @Test func noBlackFrameAtTheEnd() async throws {
        let s = transcript(speak((0..<30).map { "Sentence number \($0) has exactly eight words here." }.joined(separator: " "))).sentences(), cut = s[14].end + 0.05
        var p = HighlightPreferences(); p.count = 3; p.target = 20
        let out = try await Highlighter(preferences: p, model: nil).find(transcript(s.flatMap(\.words)), quiet, duration: 120, breaks: { a, b in cut < b && cut + 1.3 > a ? [cut...(cut + 1.3)] : [] }).candidates
        #expect(!out.isEmpty && out.allSatisfy { $0.end <= cut || $0.start >= cut })
    }
}

@Suite struct Moments {
    func one(_ texts: [String], gap: Double = 0.2) -> [Sentence] { var t = 0.0; return texts.map { x in let w = speak(x, from: t); t = w.last!.end + gap; return Sentence(words: w) } }
    @Test func loudnessAloneIsNotAMoment() {
        var l = [Float](repeating: -30, count: 600); for i in 20..<60 { l[i] = -6 }
        let s = one(["We are walking to the shop now.", "The door is over there I think."]), h = Highlighter(preferences: .init(), model: nil)
        let noise = Signals(loudness: l, events: [SoundEvent(kind: .action, start: 0, end: 6, confidence: 0.9)]), laugh = Signals(loudness: l, events: [SoundEvent(kind: .laughter, start: 1, end: 4, confidence: 0.9)])
        #expect(h.salience(s[0], noise) < 0.6); #expect(h.salience(s[0], laugh) > 1.6)
    }
    @Test func theCauseComesWithTheReaction() async throws {
        let s = one((0..<30).map { "Plain line number \($0) about the walls and the floor here." }), at = s[15]
        let sig = Signals(loudness: [Float](repeating: -30, count: 1500), events: [SoundEvent(kind: .laughter, start: at.end, end: at.end + 1.2, confidence: 0.9)])
        var p = HighlightPreferences(); p.count = 1; p.target = 15
        let c = try #require(try await Highlighter(preferences: p, model: nil).find(transcript(s.flatMap(\.words)), sig, duration: 150).candidates.first)
        #expect(c.start <= s[13].start + 0.1 && c.end >= at.end)
    }
    @Test func recordingsAreRecognised() {
        func f(_ title: String, _ text: String = "") -> ContentFocus { Highlighter.focus(.automatic, recording: title, text: text, quiet) }
        #expect(f("PROP HUNT Gameplay on GTA 5") == .gaming); #expect(f("iShowSpeed vs World's Most Athletic Robots") == .streamer); #expect(f("The history of bread") == .conversation)
        #expect(Highlighter.focus(.gaming, recording: "bread", text: "", quiet) == .gaming)
    }
    @Test func unclearStoriesFailTheGate() {
        let s = one(["He said it was over there and then we left.", "Yes and that one too, which nobody had told me about until the very last day.", "Right, so we came back and it was gone from the table."]), h = Highlighter(preferences: .init(), model: nil)
        var m = Moment(first: 0, last: 2, category: .interesting, why: "", hook: 7, interest: 7, payoff: 7, standalone: 7, share: 7, coherence: 7, context: 7, fun: 7, relevance: 7); m.surprise = 7; m.insight = 7; m.fresh = 7
        var clear = Story(who: "He", setup: "A", event: "B", ending: "C"); clear.kind = .story; clear.clear = 2; clear.cause = "B"
        var not = clear; not.clear = 0
        #expect(h.score(0...2, s, quiet, m, story: not).scores.overall < Highlighter.gate); #expect(h.score(0...2, s, quiet, m, story: clear).scores.overall > h.score(0...2, s, quiet, m, story: not).scores.overall + 10)
    }
    @Test func olderFilesStillOpen() throws {
        let old = #"{"id":"a","start":1,"end":9,"category":"funny","scores":{"hook":50,"context":70},"reasons":["x"],"excerpt":"hi","proposedBy":"signals","metadata":{"titles":["My edit"],"hooks":[],"description":"","hashtags":[],"platform":"TikTok","thumbnailText":""}}"#
        let c = try JSONDecoder().decode(Candidate.self, from: Data(old.utf8)); #expect(c.title == "My edit" && c.scores.context == 70 && c.scores.clarity == 70)
        #expect(try JSONDecoder().decode(ExportSettings.self, from: Data(#"{"aspect":"1:1"}"#.utf8)).aspect == .square)
        #expect(try JSONDecoder().decode(HighlightPreferences.self, from: Data(#"{"count":4}"#.utf8)).count == 4)
    }
}

@Suite struct PlayerCamera {
    func scene(_ f: (Int) -> [Face]) -> SceneAnalysis { SceneAnalysis(fps: 30, frames: 600, cuts: [], samples: stride(from: 0, to: 600, by: 5).map { FaceSample(frame: $0, faces: f($0)) }) }
    @Test func aSteadyCornerFaceIsTheCamera() throws {
        let r = try #require(Facecam.find(scene { i in [Face(x: 0.04 + sin(Double(i) / 9) * 0.014, y: 0.75 + cos(Double(i) / 13) * 0.012, width: 0.07, height: 0.13)] }, source: (1920, 1080), panel: 1.56))
        #expect(r.contains(CGPoint(x: 0.075, y: 0.81)) && r.minX >= 0 && r.maxY <= 1.0001 && r.width < 0.45)
    }
    @Test func aPortraitInAHealthBarIsNot() { // from the boxing match in the test stream
        #expect(Facecam.find(scene { i in [Face(x: 0.915 + (i % 2 == 0 ? 0.001 : -0.001), y: 0.05, width: 0.031, height: 0.06)] }, source: (1920, 1080), panel: 1.56) == nil)
    }
    @Test func theCameraIgnoresAPortrait() { // it once followed one and missed a boxing match
        var a = scene { i in [Face(x: 0.915 + (i % 2 == 0 ? 0.001 : -0.001), y: 0.05, width: 0.031, height: 0.06)] }
        a.cuts = [a.frames / 4, a.frames / 2]
        #expect(CameraPlanner.plan(Facecam.withoutPortraits(a), crop: (0.316, 1), followSpeaker: true).x.allSatisfy { abs($0 - 0.5) < 0.001 })
        var b = scene { i in [Face(x: 0.7 + sin(Double(i) / 9) * 0.014, y: 0.3, width: 0.08, height: 0.14)] }; b.cuts = a.cuts // a seated person keeps moving
        #expect(CameraPlanner.plan(Facecam.withoutPortraits(b), crop: (0.316, 1), followSpeaker: true).x.contains { $0 > 0.65 })
    }
    @Test func peopleTalkingAreNot() {
        #expect(Facecam.find(scene { _ in [Face(x: 0.4, y: 0.3, width: 0.25, height: 0.4)] }, source: (1920, 1080), panel: 1.56) == nil)
        #expect(Facecam.find(scene { i in [Face(x: 0.05 + Double(i) / 700, y: 0.4, width: 0.08, height: 0.14)] }, source: (1920, 1080), panel: 1.56) == nil)
        #expect(Facecam.find(scene { _ in [] }, source: (1920, 1080), panel: 1.56) == nil)
    }
}

@Suite struct OpeningTitles {
    @Test(arguments: TitleStyle.presets) func everyPresetFitsAndLeaves(_ s: TitleStyle) throws {
        for a in AspectRatio.allCases {
            let size = CGSize(width: a.size.width, height: a.size.height), t = TitleRenderer("I Just Lost to a Robot in Basketball and Football", style: s, canvas: size)
            #expect(t.image != nil && CGRect(origin: .zero, size: size).contains(t.frame), "\(s.name) \(a.rawValue)")
            #expect((t.pose(at: 0.5)?.alpha ?? 0) > 0.95); #expect(t.pose(at: s.duration + 0.1) == nil)
        }
    }
}
