import Foundation
import Testing
@testable import PulsoKit

struct ExportNameTests {
    @Test func anotherExportIsNeverWrittenOver() throws {
        let d = FileManager.default.temporaryDirectory.appending(path: "pulso-names-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: d) }
        let base = d.appending(path: "01 He Wins vs. the Robot"), video = base.appendingPathExtension("mp4")
        #expect(Pipeline.free(base, mine: nil) == base)
        try Data("a".utf8).write(to: video)
        #expect(Pipeline.free(base, mine: nil).lastPathComponent == "01 He Wins vs. the Robot 2")
        #expect(Pipeline.free(base, mine: d.appending(path: "02 Other.mp4")).lastPathComponent == "01 He Wins vs. the Robot 2")
        #expect(Pipeline.free(base, mine: video) == base) // the same clip again
        try Data("b".utf8).write(to: d.appending(path: "01 He Wins vs. the Robot 2.mp4"))
        #expect(Pipeline.free(base, mine: nil).lastPathComponent == "01 He Wins vs. the Robot 3")
    }
    @Test func aFullDiskIsNoticedBeforeTheWork() throws {
        let d = FileManager.default.temporaryDirectory.appending(path: "not-there-yet/clips")
        try Pipeline.room(for: 1000, in: [d])
        #expect(throws: PulsoError.self) { try Pipeline.room(for: 1e16, in: [d]) }
    }
}
