import Foundation

/// The same moment edited in another way. Each one changes the cut, the movement and the sound, not only the colour.
public struct Variation: Identifiable, Sendable {
    public var name: String, about: String
    public var id: String { name }
    let change: @Sendable (inout ExportSettings, ContentFocus?) -> Void
    public func settings(_ s: ExportSettings, for focus: ContentFocus?) -> ExportSettings { var s = s; change(&s, focus); if focus == .recitation { s.suit(focus, nil) }; return s }

    public static let all: [Variation] = [
        Variation(name: "Fast", about: "Pauses cut out, the view steps closer between sentences, vivid colour, lively music") { s, f in
            s.tighten = true; s.pulse = 1; s.grade = .preset("Vibrant")!; s.music = f == .gaming ? .gaming : .energetic; s.musicLevel = 0.45; s.effects = true
            s.style = f == .conversation ? .preset("Conversation")! : .boldPop
        },
        Variation(name: "Cinematic", about: "No cuts, dark colour, slow music, quiet captions") { s, _ in
            s.tighten = false; s.pulse = 0; s.grade = .preset("Dark")!; s.music = .cinematic; s.musicLevel = 0.5; s.effects = false; s.style = .preset("Cinematic")!
        },
        Variation(name: "Clean", about: "Only the recording and small captions: no title, music or effects") { s, _ in
            s.tighten = true; s.pulse = 0; s.grade = .natural; s.music = nil; s.musicFile = nil; s.effects = false; s.titles = false; s.style = .preset("Professional Interview")!
        },
        Variation(name: "Documentary", about: "The whole picture stays visible, muted colour, calm music") { s, _ in
            s.tighten = false; s.pulse = 0; s.framing = .blur; s.grade = .preset("Muted")!; s.music = .documentary; s.musicLevel = 0.45; s.effects = false; s.style = .preset("Cinematic")!
        },
    ]
    public static func named(_ n: String) -> Variation? { all.first { $0.name.caseInsensitiveCompare(n) == .orderedSame } }
}
