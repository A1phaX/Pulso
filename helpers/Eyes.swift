// pulso-eyes: describes short runs of video frames with Apple's on-device model.
//
// A separate program because image input needs the macOS 27 SDK, while the app is built with 26.x (see scripts/env.sh).
// Input is a file of JSON lines, {"id":3,"gap":4,"frames":["a.jpg",…]}. Each answer is one JSON line on stdout.
// It uses SystemLanguageModel only. Nothing leaves the Mac.
import Foundation
import FoundationModels
import ImageIO

struct Request: Codable { var id: Int; var gap: Double; var frames: [String] }
struct Answer: Codable { var id: Int; var text: String?; var error: String? }

@main struct Eyes {
    static func say(_ a: Answer) { print(String(decoding: try! JSONEncoder().encode(a), as: UTF8.self)) }
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        let model = SystemLanguageModel.default
        guard case .available = model.availability, model.capabilities.contains(.vision) else { say(Answer(id: -1, error: "The on-device model cannot read images on this Mac.")); exit(3) }
        if CommandLine.arguments.dropFirst().first == "--check" { print("ok"); return }
        guard CommandLine.arguments.count == 2, let d = try? String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8) else { exit(2) }
        for line in d.split(separator: "\n") {
            guard let r = try? JSONDecoder().decode(Request.self, from: Data(line.utf8)) else { continue }
            let images = r.frames.compactMap { p in CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }
            guard !images.isEmpty else { say(Answer(id: r.id, error: "no frames")); continue }
            // The model sometimes refuses a whole run because of one frame, so a refused run is tried again with fewer.
            var failure = ""
            for set in [images, stride(from: 0, to: images.count, by: 2).map { images[$0] }, stride(from: 1, to: images.count, by: 2).map { images[$0] }] where !set.isEmpty {
                do { say(Answer(id: r.id, text: try await look(set, gap: set.count == images.count ? r.gap : r.gap * 2))); failure = ""; break } catch { failure = "\(error)".prefix(200).description }
            }
            if !failure.isEmpty { say(Answer(id: r.id, error: failure)) }
        }
    }

    static func look(_ images: [CGImage], gap: Double) async throws -> String {
        let s = LanguageModelSession(model: .default, instructions: "You describe what happens across video frames, in order. Name actions, objects and results. Say only what is visible. Do not guess feelings, names or reasons.")
        return try await s.respond(options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 110)) {
            "These \(images.count) frames are \(Int(gap)) seconds apart. In one or two short sentences, what happens from the first to the last?"
            for (i, im) in images.enumerated() { Attachment(im).label("Frame \(i + 1)") }
        }.content
    }
}
