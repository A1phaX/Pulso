import Foundation
import Vision

/// macOS did not answer a question about a picture. Seen once in a 3-hour video: its text reader waited for the Neural Engine for good, and PULSO with it.
struct Silent: LocalizedError {
    /// Whether macOS let go after it was told to stop, so that asking again can work.
    let free: Bool
    var errorDescription: String? { "macOS stopped answering while PULSO was looking at the picture. Close PULSO, open it again and start this video once more. It goes on from where it was." }
}

/// Waits for `work` no longer than `limit` seconds. After that it calls `cancel` and gives the work `grace` seconds to end.
func within(_ limit: Double, grace: Double = 10, cancel: @escaping () -> Void, _ work: @escaping () throws -> Void) throws {
    final class Box: @unchecked Sendable { var result: Result<Void, Error>? }
    struct Carried: @unchecked Sendable { let work: () throws -> Void }
    let box = Box(), done = DispatchSemaphore(value: 0), c = Carried(work: work)
    DispatchQueue.global(qos: .userInitiated).async { box.result = Result { try c.work() }; done.signal() }
    if done.wait(timeout: .now() + limit) == .success { return try box.result!.get() }
    cancel()
    let free = done.wait(timeout: .now() + grace) == .success
    log("macOS did not answer about a picture within \(Int(limit)) s, \(free ? "and let go when told to stop" : "and did not let go either")")
    throw Silent(free: free)
}

/// Asks again when macOS went silent but let go.
func patient<T>(_ times: Int, _ f: () throws -> T) throws -> T {
    for _ in 1..<max(1, times) { do { return try f() } catch let e as Silent where e.free { log("asking macOS about the picture again") } }
    return try f()
}

extension VNImageRequestHandler {
    private static let first = NSLock()
    nonisolated(unsafe) private static var answered = false
    /// `perform` with a time limit, asked up to three times. An answer takes a fraction of a second, a few seconds on a busy Mac.
    /// The first one after an update can take most of a minute while macOS prepares, so it gets longer.
    /// A request that was cancelled can be used again and reads the same (checked 22 times on a real picture).
    func ask(_ r: [VNRequest]) throws {
        let known = Self.first.withLock { Self.answered }
        try patient(3) { try within(known ? 20 : 300, cancel: { r.forEach { $0.cancel() } }) { try self.perform(r) } }
        Self.first.withLock { Self.answered = true }
    }
}
