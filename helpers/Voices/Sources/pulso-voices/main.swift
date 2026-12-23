import FluidAudio
import Foundation

// pulso-voices fetch <models folder>            gets the speech models once
// pulso-voices split <models folder> <wav>      prints who speaks when, as JSON
struct Turn: Encodable { var who: Int; var start: Double; var end: Double }
let a = CommandLine.arguments
guard a.count >= 3, ["fetch", "split"].contains(a[1]), a[1] == "fetch" || a.count >= 4 else { FileHandle.standardError.write(Data("usage: pulso-voices fetch|split <models> [wav]\n".utf8)); exit(2) }
do {
    var c = OfflineDiarizerConfig.default; c.postProcessing.exclusiveSegments = true
    let m = OfflineDiarizerManager(config: c)
    try await m.prepareModels(directory: URL(fileURLWithPath: a[2]))
    if a[1] == "split" {
        let r = try await m.process(URL(fileURLWithPath: a[3])) { done, all in print("PROGRESS \(done) \(all)"); fflush(stdout) }
        var ids: [String: Int] = [:] // numbered in the order they first speak
        let turns = r.segments.sorted { $0.startTimeSeconds < $1.startTimeSeconds }.map { s -> Turn in let n = ids[s.speakerId] ?? ids.count; ids[s.speakerId] = n; return Turn(who: n, start: Double(s.startTimeSeconds), end: Double(s.endTimeSeconds)) }
        print("RESULT " + String(decoding: try JSONEncoder().encode(turns), as: UTF8.self))
    }
} catch { FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8)); exit(1) }
