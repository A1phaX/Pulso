import Foundation
import Testing
@testable import PulsoKit

/// Stopping has to reach work that runs off to the side, or it goes on unseen after the person pressed Stop.
struct StopTests {
    /// macOS once never answered about a picture. PULSO has to notice, ask it to stop, and say so.
    @Test func silenceIsNoticed() throws {
        final class Flag: @unchecked Sendable { var on = false }
        let told = Flag(), start = Date()
        do { try within(0.2, grace: 2, cancel: { told.on = true }) { while !told.on { usleep(5000) } }; Issue.record("expected silence") } catch let e as Silent { #expect(e.free) }
        do { try within(0.2, grace: 0.2, cancel: {}) { sleep(3) }; Issue.record("expected silence") } catch let e as Silent { #expect(!e.free) }
        #expect(Date().timeIntervalSince(start) < 2)
        try within(5, cancel: {}) {}
        #expect(throws: PulsoError.self) { try within(5, cancel: {}) { throw PulsoError("no") } }
        var n = 0; #expect(try patient(3) { () throws -> Int in n += 1; if n < 3 { throw Silent(free: true) }; return n } == 3)
        n = 0; #expect(throws: Silent.self) { try patient(3) { () throws -> Int in n += 1; throw Silent(free: false) } }; #expect(n == 1)
        n = 0; #expect(throws: Silent.self) { try patient(3) { () throws -> Int in n += 1; throw Silent(free: true) } }; #expect(n == 3)
    }
    @Test(.timeLimit(.minutes(1))) func aStopReachesWorkOffToTheSide() async throws {
        let t = Task { try await aside { while true { try Task.checkCancellation(); usleep(2000) } } as Void }
        try await Task.sleep(for: .milliseconds(100)); t.cancel()
        await #expect(throws: CancellationError.self) { try await t.value }
    }
    /// Apple's text reader cannot be interrupted while it prepares itself, so the caller must not wait for it.
    @Test func aStopDoesNotWaitForWorkThatCannotStop() async throws {
        let t = Task { try await aside { sleep(4) } as Void }, began = Date()
        try await Task.sleep(for: .milliseconds(100)); t.cancel()
        await #expect(throws: CancellationError.self) { try await t.value }
        #expect(Date().timeIntervalSince(began) < 3)
    }
    @Test func sideWorkGivesItsResultOrItsError() async throws {
        #expect(try await aside { 7 } == 7)
        await #expect(throws: PulsoError.self) { try await aside { throw PulsoError("no") } as Void }
        let t = Task { withUnsafeCurrentTask { $0?.cancel() }; return try await aside { 1 } }
        await #expect(throws: CancellationError.self) { try await t.value }
    }
}
