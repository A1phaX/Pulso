import Foundation

/// Writes the titles while the search still goes on, one clip after the other, and hands over each clip that is completely finished.
/// The model answers two requests side by side in about the time of one and a half.
final class TitleDesk: @unchecked Sendable {
    private let line: Timeline, recording: String, model: (any LanguageModel)?, look: @Sendable (Candidate) async throws -> Double
    private let lock = NSLock()
    private var last: Task<Void, any Error>?, done: [Candidate] = []
    var ready: (@Sendable ([Candidate]) -> Void)?
    init(_ line: Timeline, recording: String, model: (any LanguageModel)?, look: @escaping @Sendable (Candidate) async throws -> Double) { self.line = line; self.recording = recording; self.model = model; self.look = look }

    func take(_ c: Candidate) async {
        lock.withLock {
            let before = last
            last = Task { [self] in
                try await before?.value; try Task.checkCancellation()
                var c = c; let used = lock.withLock { done.map(\.title) }
                c.metadata = try await MetadataWriter.write(c, timeline: line, recording: recording, used: used, model: model)
                c.scores.visual = try await look(c)
                let all = lock.withLock { done.append(c); return done }
                ready?(all)
            }
        }
    }
    func finish() async throws {
        let t = lock.withLock { last }
        try await withTaskCancellationHandler { try await t?.value } onCancel: { t?.cancel() }
    }
    func metadata(_ id: String) -> ClipMetadata? { lock.withLock { done.first { $0.id == id }?.metadata } }
}
