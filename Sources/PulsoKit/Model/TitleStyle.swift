import Foundation

/// How the opening title looks. Separate from captions: it says why to watch, captions say what is spoken.
/// Sizes are in pixels on a 1080-wide canvas.
public struct TitleStyle: Codable, Hashable, Sendable {
    public enum Animation: String, Codable, CaseIterable, Sendable { case fade, pop, rise, drop, wipe, none }
    public enum Backing: String, Codable, CaseIterable, Sendable { case none, lines, card }

    public var name: String
    public var font = "Avenir Next"
    public var weight = 0.56
    public var size = 78.0
    public var uppercase = false
    public var color = RGBA(0xFFFFFF)
    public var backing = Backing.none
    public var backingColor = RGBA(0x101014, 0.85)
    public var outline = 0.0
    public var outlineColor = RGBA(0x000000)
    public var shadow = 0.0
    public var shadowColor = RGBA(0x000000, 0.75)
    public var lineSpacing = 1.18
    /// Vertical centre, 0 top to 1 bottom. Nil lets PULSO find a spot clear of faces, on-screen text and captions.
    public var position: Double? = nil
    /// Seconds on screen, counting the way out.
    public var duration = 2.8
    public var animation = Animation.pop
    public init(name: String) { self.name = name }

    private static func make(_ n: String, _ f: (inout TitleStyle) -> Void) -> TitleStyle { var s = TitleStyle(name: n); f(&s); return s }
    public static let headline = make("Headline") { $0.color = RGBA(0x0E0E12); $0.backing = .lines; $0.backingColor = RGBA(0xFFFFFF); $0.lineSpacing = 1.52 }
    public static let presets: [TitleStyle] = [
        headline,
        make("Interview") { $0.font = "Helvetica Neue"; $0.weight = 0.4; $0.size = 60; $0.backing = .card; $0.backingColor = RGBA(0x101012, 0.78); $0.lineSpacing = 1.24; $0.animation = .fade; $0.duration = 3.2 },
        make("Night") { $0.backing = .lines; $0.backingColor = RGBA(0x0E0E12, 0.94); $0.lineSpacing = 1.52; $0.animation = .rise },
        make("Loud") { $0.weight = 0.62; $0.size = 92; $0.uppercase = true; $0.outline = 16; $0.shadow = 10; $0.lineSpacing = 1.1 },
        make("Clean") { $0.weight = 0.4; $0.size = 76; $0.shadow = 22; $0.animation = .fade },
        make("Sunshine") { $0.color = RGBA(0x17120A); $0.backing = .card; $0.backingColor = RGBA(0xFFD84D); $0.size = 74 },
        make("Arcade") { $0.font = "Futura"; $0.weight = 0.4; $0.size = 80; $0.uppercase = true; $0.color = RGBA(0xB6FF3C); $0.outline = 13; $0.outlineColor = RGBA(0x1B0B3B); $0.animation = .drop },
        make("Editorial") { $0.font = "Georgia"; $0.weight = 0.4; $0.size = 74; $0.shadow = 20; $0.animation = .fade },
        make("Rounded") { $0.font = "Arial Rounded MT Bold"; $0.weight = 0; $0.size = 72; $0.backing = .card; $0.backingColor = RGBA(0xE23B4E); $0.animation = .drop },
    ]
    public static func suited(to f: ContentFocus) -> TitleStyle { f == .conversation ? preset("Interview") ?? headline : headline }
    public static func preset(_ n: String) -> TitleStyle? { presets.first { $0.name.caseInsensitiveCompare(n) == .orderedSame } }
}
