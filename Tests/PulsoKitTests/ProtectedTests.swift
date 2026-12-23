import CoreGraphics
import Foundation
import Testing
@testable import PulsoKit

@Suite struct ProtectedTests {
    let wide = 16.0 / 9, tall = 9.0 / 16
    /// A moving game with the given text boxes in every look. Tiles in `still` hold the same edges every time.
    func looks(_ text: [CGRect], still: Set<Int> = []) -> [Protected.Look] {
        (0..<10).map { t in
            var e = [SIMD2<Float>](repeating: .zero, count: Protected.wide * Protected.high)
            for y in 0..<Protected.high { for x in 0..<Protected.wide where (x + y) % 3 == 0 {
                let a = still.contains(y / 10 * Protected.columns + x / 10) ? 1 : Float((x * 7 + y * 13 + t * 29) % 17)
                e[y * Protected.wide + x] = SIMD2(cos(a), sin(a))
            } }
            return Protected.Look(edges: e, text: text)
        }
    }

    @Test func fixedTextAndStillBarsAreFound() {
        let feed = CGRect(x: 0.8, y: 0.06, width: 0.16, height: 0.05), bar = Set((3...9).map { 24 * Protected.columns + $0 })
        let r = Protected.regions(looks([feed], still: bar))
        #expect(r.count == 2 && r.contains { $0.contains(CGPoint(x: feed.midX, y: feed.midY)) } && r.contains { $0.minX < 0.1 && $0.minY > 0.85 })
    }
    @Test func textThatPassesByIsNotFixed() {
        var l = looks([]); l[2].text = [CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.1)]
        #expect(Protected.regions(l).isEmpty)
    }
    @Test func aPictureThatNeverMovesHasNoFixedPartsOfItsOwn() {
        #expect(Protected.regions(looks([], still: Set(0..<(Protected.columns * Protected.rows)))).isEmpty)
    }
    @Test func nothingIsMovedWhenTheCropCutsNothing() {
        #expect(Protected.choose([CGRect(x: 0.42, y: 0.03, width: 0.16, height: 0.05)], source: wide, out: tall) == .crop)
        #expect(Protected.choose([CGRect(x: 0, y: 0, width: 0.2, height: 0.1)], source: wide, out: wide) == .crop)
    }
    @Test func everyPieceThatWouldBeCutIsShownWholeAndNothingOverlaps() throws {
        let hud = [CGRect(x: 0.02, y: 0.03, width: 0.15, height: 0.08), CGRect(x: 0.8, y: 0.05, width: 0.18, height: 0.1), CGRect(x: 0.83, y: 0.88, width: 0.14, height: 0.08)]
        guard case .split(let l) = Protected.choose(hud, source: wide, out: tall) else { Issue.record("expected a split"); return }
        #expect(l.pieces.count == 4); for h in hud { #expect(l.pieces.dropFirst().contains { $0.from == h }) }
        for (i, a) in l.pieces.enumerated() {
            #expect(a.to.minX >= -0.001 && a.to.maxX <= 1.001 && a.to.minY >= -0.001 && a.to.maxY <= 1.001)
            #expect(abs((a.from.width * wide / a.from.height) / (a.to.width * tall / a.to.height) - 1) < 0.02) // never stretched
            for b in l.pieces[(i + 1)...] { let o = a.to.intersection(b.to); #expect(o.isNull || o.width * o.height < 1e-6) }
        }
        #expect(l.pieces[0].to.height >= 0.55)
    }
    @Test func aScreenFullOfInformationIsShownWhole() {
        #expect(Protected.choose([CGRect(x: 0.1, y: 0.05, width: 0.8, height: 0.1)], source: wide, out: tall) == .whole)
        #expect(Protected.choose((0..<8).map { CGRect(x: 0.01, y: Double($0) * 0.12, width: 0.1, height: 0.05) }, source: wide, out: tall) == .whole)
    }
    @Test func aScoreboardAcrossTheMiddleIsKeptOnceByZoomingOut() {
        guard case .split(let l) = Protected.choose([CGRect(x: 0.31, y: 0, width: 0.38, height: 0.07)], source: wide, out: tall) else { Issue.record("expected a layout"); return }
        #expect(l.pieces.count == 1 && l.pieces[0].from.minX <= 0.31 && l.pieces[0].from.maxX >= 0.69 && l.pieces[0].to.height > 0.75)
    }
    @Test func aMinimapIsKeptLargeEnoughToRead() {
        guard case .split(let l) = Protected.choose([CGRect(x: 0.04, y: 0.04, width: 0.15, height: 0.4)], source: wide, out: tall) else { Issue.record("expected a layout"); return }
        #expect(l.pieces.count == 2 && l.pieces[1].to.width > 0.15 * 1.25)
        // One piece lies over a corner, and the action keeps the whole height.
        #expect(l.pieces[0].to == CGRect(x: 0, y: 0, width: 1, height: 1) && l.pieces[1].to.minY >= 0.19 && l.pieces[1].to.maxY <= 0.4)
    }
    @Test func theFrameAroundThePlayersCameraIsNotGameInformation() {
        let cam = CGRect(x: 0, y: 0.12, width: 0.21, height: 0.24), out = CGSize(width: 1080, height: 1920)
        #expect(Protected.plan([CGRect(x: 0.12, y: 0.07, width: 0.07, height: 0.07)], camera: cam, source: wide, out: out).pieces == nil)
        let p = Protected.plan([CGRect(x: 0.85, y: 0.85, width: 0.13, height: 0.1)], camera: cam, source: wide, out: out).pieces
        #expect(p?.first?.from == cam && p?.count == 3 && p?.allSatisfy { $0.to.maxY <= 1.001 } == true)
    }

    @Test func aListOfKeysIsNotInformation() {
        let r = CGRect(x: 0, y: 0.6, width: 0.12, height: 0.3), none: [SIMD2<Float>] = []
        func looks(_ t: [[String]]) -> [Protected.Look] { t.map { w in .init(edges: none, text: w.indices.map { CGRect(x: 0.02, y: 0.62 + Double($0) * 0.05, width: 0.06, height: 0.03) }, said: w) } }
        #expect(Protected.idle(r, looks(Array(repeating: ["e interact", "shift sprint", "f torch"], count: 8))))
        #expect(!Protected.idle(r, looks(Array(repeating: ["home 3", "away 2"], count: 8))))
        #expect(!Protected.idle(r, looks((0..<8).map { ["player\($0) shot rook\($0)", "ann beat bo\($0)"] })))
    }
    @Test func theSideOfACameraWindowIsFound() {
        let W = Protected.wide, H = Protected.high, box = CGRect(x: 0.84, y: 0.7, width: 0.12, height: 0.25)
        func look(_ k: Int, line: Bool) -> [SIMD2<Float>] { var e = [SIMD2<Float>](repeating: .zero, count: W * H); for y in 0..<H { for x in stride(from: (y * 7 + k * 5) % 11, to: W, by: 11) { e[y * W + x] = (x + y + k) % 2 == 0 ? SIMD2(1, 0) : SIMD2(-1, 0) } }; if line { for y in 180..<H { e[y * W + 392] = SIMD2(1, 0) } }; return e }
        #expect(Facecam.framed(box, (0..<10).map { look($0, line: true) }) && !Facecam.framed(box, (0..<10).map { look($0, line: false) }))
    }
    @Test func aTinyIconDoesNotEarnARow() {
        let map = CGRect(x: 0.02, y: 0.03, width: 0.13, height: 0.3), icon = CGRect(x: 0.88, y: 0.08, width: 0.08, height: 0.04)
        guard case .split(let l) = Protected.choose([map, icon], source: 16.0 / 9, out: 9.0 / 16) else { Issue.record("expected a layout"); return }
        #expect(l.pieces.count == 2 && l.pieces[0].to.height == 1 && l.pieces[1].from == map)
        // A kill feed is worth keeping.
        guard case .split(let k) = Protected.choose([map, CGRect(x: 0.75, y: 0.05, width: 0.22, height: 0.12)], source: 16.0 / 9, out: 9.0 / 16) else { Issue.record("expected a layout"); return }
        #expect(k.pieces.count == 3)
    }
    @Test func aNameLabelIsNeverTorn() {
        let label = CGRect(x: 0.07, y: 0.03, width: 0.18, height: 0.06), part = CGRect(x: 0.02, y: 0.02, width: 0.15, height: 0.08)
        func looks(_ n: Int, _ t: CGRect) -> [Protected.Look] { (0..<10).map { .init(edges: [], text: $0 < n ? [t] : []) } }
        #expect(Protected.grown(part, looks(6, label)).maxX >= 0.25)
        // Words seen once, or beside the box, change nothing.
        #expect(Protected.grown(part, looks(1, label)) == part && Protected.grown(part, looks(9, CGRect(x: 0.4, y: 0.03, width: 0.1, height: 0.05))) == part)
    }
    @Test func theActionShowsNoScrapOfWhatWasMoved() {
        let label = CGRect(x: 0.02, y: 0.02, width: 0.24, height: 0.08), crop = CGRect(x: 0.22, y: 0, width: 0.56, height: 1)
        let n = Protected.aside(crop, [label], [label])
        #expect(n.minX > label.maxX && n.maxX <= 1 && n.width == crop.width)
        // Not when something else would be cut on the other side, or when both sides hold a scrap.
        let bar = CGRect(x: 0.23, y: 0.5, width: 0.1, height: 0.05)
        #expect(Protected.aside(crop, [label], [label, bar]) == crop && Protected.aside(crop, [label, CGRect(x: 0.75, y: 0, width: 0.2, height: 0.1)], [label]) == crop)
    }
    @Test func aMontageLeavesADeadScreen() {
        let dark = [Double](repeating: 5, count: 20)
        func lively(_ k: Int) -> [Double] { (0..<20).map { Double(80 + ($0 * 31 + k * 17) % 90) } }
        let g = (0..<40).map { $0 < 24 ? lively($0) : dark } // 12 seconds of play, then 8 seconds of black
        let b = Pipeline.livelier(g, around: 12, long: 6)
        #expect(b != nil && b! < 9 && b! >= 5)
        #expect(Pipeline.livelier(g, around: 2, long: 6) == nil && Pipeline.livelier((0..<40).map { _ in dark }, around: 5, long: 6) == nil)
    }
    @Test func wordsThatOnlyCrossTheSameSpotAreNotFixed() {
        func at(_ y: Double, _ h: Double) -> Protected.Look { .init(edges: [SIMD2<Float>](repeating: .zero, count: Protected.wide * Protected.high), text: [CGRect(x: 0.25, y: y, width: 0.5, height: h)], said: ["words"]) }
        let empty = Protected.Look(edges: [SIMD2<Float>](repeating: .zero, count: Protected.wide * Protected.high), text: [])
        // A big word, a title card and a line of a page, none of them there for long.
        #expect(Protected.regions(Array(repeating: at(0.42, 0.18), count: 3) + Array(repeating: at(0.5, 0.09), count: 2) + Array(repeating: at(0.56, 0.035), count: 3) + Array(repeating: empty, count: 8)).isEmpty)
        #expect(Protected.regions(Array(repeating: at(0.05, 0.04), count: 8) + Array(repeating: empty, count: 8)).count == 1)
    }
}
