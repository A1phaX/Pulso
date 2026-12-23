import Foundation
import Testing
@testable import PulsoKit

struct GenreTests {
    @Test func weightsAlwaysAddUpToOne() {
        for k in Genre.Kind.allCases { for f in [ContentFocus.conversation, .streamer] { var s = Scores(); s.lens = f; s.genre = k; #expect(abs(s.weighting.reduce(0) { $0 + $1.2 } - 1) < 0.011) } }
    }
    @Test func aLessonIsJudgedByWhatItTeachesAndAJokeByItsLaugh() {
        var dry = Scores(); dry.lens = .conversation; dry.insight = 95; dry.context = 80; dry.coherence = 80; dry.payoff = 70; dry.clarity = 80; dry.standalone = 80; dry.impact = 10; dry.surprise = 10
        var lesson = dry; lesson.genre = .lesson
        #expect(lesson.weighting.reduce(0) { $0 + lesson[keyPath: $1.1] * $1.2 } > dry.weighting.reduce(0) { $0 + dry[keyPath: $1.1] * $1.2 } + 3)
        #expect(Genre.Kind.comedy.focus == .streamer && Genre.Kind.faith.focus == .conversation)
    }
    @Test func anUnknownKindIsDescribedInItsOwnWords() {
        #expect(Genre(.other, about: "a chess analysis", wants: "the move that decides the game").note.contains("the move that decides the game"))
        #expect(Genre().note.isEmpty)
    }
    @Test func ownSizesAreEvenAndSensible() {
        var s = ExportSettings(); s.customWidth = 901; s.customHeight = 1601
        #expect(s.size == (900, 1600) && s.shape == .vertical)
        s.customWidth = 5; s.customHeight = 90000; #expect(s.size == (240, 3840))
        s.customWidth = nil; #expect(s.size == (1080, 1920))
    }
    @Test func variationsDifferInMoreThanColour() {
        let v = Variation.all.map { $0.settings(ExportSettings(), for: .conversation) }
        for i in v.indices { for j in v.indices where i < j {
            let a = v[i], b = v[j]
            #expect([a.tighten != b.tighten, a.pulse != b.pulse, a.framing != b.framing, a.music != b.music, a.style.name != b.style.name, a.titles != b.titles].filter { $0 }.count >= 2)
        } }
    }
    @Test func lostSpeechAndFrozenPicturesAreRead() {
        #expect(QualityCheck.silences("silence_start: 3.2\nx silence_end: 5.1 | silence_duration: 1.9\nsilence_start: 9", until: 10) == [3.2...5.1, 9...10])
        #expect(QualityCheck.values("freeze_duration: 2.5\nfreeze_duration: 1", "freeze_duration:") == [2.5, 1])
    }
}
