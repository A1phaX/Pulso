import Testing
@testable import PulsoKit

struct EstimateTests {
    @Test func startsNearWhatWasMeasured() {
        let e = Estimate()
        #expect((280...480).contains(e.left(video: 490, done: [:])) && (600...1100).contains(e.left(video: 7200, done: [:])))
    }
    @Test func goesDownAsStepsFinish() {
        let e = Estimate(), a = e.left(video: 600, done: [:]), b = e.left(video: 600, done: [.audio: 1, .transcribing: 0.5]), c = e.left(video: 600, done: [.titles: 0.5])
        #expect(a > b && b > c && c < 40 && e.left(video: 600, done: [.titles: 1]) == 0)
    }
    @Test func learnsThisMac() {
        var e = Estimate(); for _ in 0..<12 { e.learn(.highlights, video: 600, took: Estimate.usual(.highlights, 600) * 2) }
        #expect(abs(e.pace["Finding highlights"]! - 2) < 0.05); e.learn(.rendering, video: 600, took: 50); #expect(e.pace.count == 1)
    }
    @Test func saysItPlainly() { #expect(Estimate.words(20) == "Less than a minute left" && Estimate.words(400) == "About 7 minutes left" && Estimate.words(4000) == "About 1 h 6 min left") }
}

struct DarkFootageTests {
    @Test func darkLookHoldsBackOnDarkVideo() {
        let d = Grade.preset("Dark")!, night = d.eased(for: 55), day = d.eased(for: 120)
        #expect(day == d && night.brightness > -0.03 && night.contrast < 1.03 && night.saturation == d.saturation)
        var own = d; own.brightness = -0.1; #expect(own.eased(for: 55) == own && d.eased(for: nil) == d)
    }
    @Test func waitingScreensCount() {
        let black = [Double](repeating: 14, count: 144), lit = (0..<144).map { Double($0) }
        #expect(Pipeline.emptiness([black, black, black]) == 1 && Pipeline.emptiness([lit, lit, lit]) == 0)
        #expect(Pipeline.emptiness([black, black.map { $0 + 9 }, black]) == 0 && Pipeline.emptiness([]) == 0)
    }
}
