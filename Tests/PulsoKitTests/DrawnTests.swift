import Testing
@testable import PulsoKit

struct DrawnTests {
    @Test func slidesAreToldFromFilm() {
        // A line of writing across an even black picture.
        let slide = Drawn.width(480, 270) { x, y in (100..<112).contains(y) && (40..<440).contains(x) && x % 3 != 0 ? 230 : 16 }
        #expect(slide.map { $0 > 0.8 && $0 < 0.86 } == true)
        // White paper works the same way, and a small drawing in the middle fits the crop.
        #expect(Drawn.width(480, 270) { x, y in (100..<140).contains(y) && (200..<270).contains(x) ? 20 : 235 }.map { $0 < 0.2 } == true)
        // Dark film has noise. An empty screen has nothing to lose.
        #expect(Drawn.width(480, 270) { x, y in UInt8(16 + (x * 7 + y * 13) % 24) } == nil)
        #expect(Drawn.width(480, 270) { _, _ in 16 } == nil)
    }
    @Test func aSpeakerBeforeAPlainCurtainIsNoSlide() {
        // The first shot shows a speaker who turns away for a while, the second a slide.
        let seen = Drawn.withoutPeople(Array(repeating: 0.6, count: 12), every: 15, faces: [0, 5, 10, 15], cuts: [90])
        #expect(seen.prefix(6).allSatisfy { $0 == nil } && seen.suffix(6).allSatisfy { $0 == 0.6 })
        #expect(Drawn.withoutPeople([0.6, nil], every: 15, faces: [], cuts: []) == [0.6, nil])
    }
    @Test func aLessonStaysWhole() {
        #expect(Drawn.shots([0.9, 0.9, nil, 0.8, 0.2, 0.9], every: 15, crop: 0.316, total: 90, cuts: []) == [0...89])
        // A slide shown for a while between filmed parts, from cut to cut.
        let some: [Double?] = Array(repeating: nil, count: 10) + Array(repeating: 0.9, count: 6) + Array(repeating: nil, count: 10)
        #expect(Drawn.shots(some, every: 15, crop: 0.316, total: 390, cuts: [148, 236]) == [148...235])
        #expect(Drawn.shots([0.9, 0.9], every: 15, crop: 1, total: 30, cuts: []).isEmpty)
    }
}
