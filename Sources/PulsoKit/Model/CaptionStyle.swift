import Foundation

public struct RGBA: Codable, Hashable, Sendable {
    public var r, g, b, a: Double
    public init(_ hex: UInt32, _ a: Double = 1) {
        r = Double(hex >> 16 & 255) / 255; g = Double(hex >> 8 & 255) / 255; b = Double(hex & 255) / 255; self.a = a
    }
    public init(red: Double, green: Double, blue: Double, alpha: Double) { r = red; g = green; b = blue; a = alpha }
    init(r: Double, g: Double, b: Double, a: Double) { self.r = r; self.g = g; self.b = b; self.a = a }
    func mixed(_ o: RGBA, _ t: Double) -> RGBA {
        RGBA(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t, a: a + (o.a - a) * t)
    }
}

/// Sizes are in pixels on a 1080-wide canvas and scale with the output width.
public struct CaptionStyle: Codable, Hashable, Sendable {
    public enum Animation: String, Codable, CaseIterable, Sendable { case none, fade, pop, bounce, slide }
    /// How the word being spoken stands out.
    public enum Highlight: String, Codable, CaseIterable, Sendable { case none, color, karaoke, box, scale, reveal }
    public enum Alignment: String, Codable, CaseIterable, Sendable { case left, center, right }

    public var name: String
    public var font = "Avenir Next"
    public var weight = 0.4          // CTFont weight trait, -1...1
    public var size = 84.0
    public var uppercase = false
    public var color = RGBA(0xFFFFFF)
    public var gradient: RGBA? = nil // lower colour of a vertical gradient
    public var highlightColor = RGBA(0xFFE14D)
    public var highlight = Highlight.color
    public var animation = Animation.fade
    public var outline = 0.0
    public var outlineColor = RGBA(0x000000)
    public var shadow = 0.0
    public var shadowColor = RGBA(0x000000, 0.7)
    public var background: RGBA? = nil
    public var letterSpacing = 0.0
    public var lineSpacing = 1.12
    public var alignment = Alignment.center
    /// Vertical centre of the caption block, 0 top to 1 bottom.
    public var position = 0.61
    public var wordsPerLine = 4
    public var charactersPerLine = 18
    public var lines = 2
    /// Emoji now and then, and key words that keep their colour.
    public var lively: Bool?
    /// Set once the person has put the captions somewhere by hand: the centre across the picture, 0 left to 1 right. Then nothing moves them.
    public var x: Double?
    /// How wide the captions may be, as a share of the picture. Only with a place of their own.
    public var width: Double?
    public init(name: String) { self.name = name }
    /// The same place and size limits on another look.
    public func placed(like o: CaptionStyle) -> CaptionStyle { guard o.x != nil else { return self }; var s = self; s.x = o.x; s.position = o.position; s.width = o.width; return s }
    /// With a width of its own the text breaks into lines that fit it.
    func fitted(_ canvas: CGSize) -> CaptionStyle {
        guard x != nil else { return self }
        let room = canvas.width * (width ?? 0.88) - size * min(canvas.width, canvas.height) / 1080 * 0.7, each = size * min(canvas.width, canvas.height) / 1080 * (uppercase ? 0.68 : 0.53)
        var s = self; let n = max(5, Int(room / max(1, each)))
        if width != nil { s.charactersPerLine = n; s.wordsPerLine = max(wordsPerLine, min(12, n / 4)) } else { s.charactersPerLine = min(charactersPerLine, n) }
        return s
    }

    private static func make(_ name: String, _ f: (inout CaptionStyle) -> Void) -> CaptionStyle { var s = CaptionStyle(name: name); f(&s); return s }

    public static let boldPop = make("Bold Pop") {
        $0.weight = 0.56; $0.size = 104; $0.uppercase = true; $0.outline = 14; $0.shadow = 10; $0.animation = .pop
        $0.highlight = .color; $0.wordsPerLine = 3; $0.charactersPerLine = 14
    }
    public static let presets: [CaptionStyle] = [
        boldPop,
        // Small and calm, on a dark band so it stays readable over a light shirt.
        make("Conversation") { $0.position = 0.71; $0.font = "Helvetica Neue"; $0.weight = 0.4; $0.size = 64; $0.color = RGBA(0xFFFFFF); $0.highlightColor = RGBA(0xFFD27A); $0.background = RGBA(0x0E1116, 0.66); $0.animation = .fade; $0.highlight = .color; $0.wordsPerLine = 6; $0.charactersPerLine = 28; $0.lineSpacing = 1.28; $0.position = 0.71 },
        make("Classic") { $0.font = "Helvetica Neue"; $0.size = 72; $0.outline = 8; $0.highlight = .none; $0.wordsPerLine = 6; $0.charactersPerLine = 26 },
        make("Minimal") { $0.font = "Helvetica Neue"; $0.weight = 0.23; $0.size = 60; $0.shadow = 8; $0.highlight = .none; $0.wordsPerLine = 6; $0.charactersPerLine = 28 },
        make("Karaoke") { $0.size = 88; $0.outline = 10; $0.highlight = .karaoke; $0.highlightColor = RGBA(0x4DE1FF) },
        make("Creator Punch") { $0.weight = 0.62; $0.size = 132; $0.uppercase = true; $0.outline = 18; $0.shadow = 12; $0.animation = .bounce; $0.highlightColor = RGBA(0x5CFF5C); $0.wordsPerLine = 2; $0.charactersPerLine = 11; $0.lines = 1 },
        make("Gaming") { $0.font = "Futura"; $0.size = 96; $0.uppercase = true; $0.outline = 12; $0.outlineColor = RGBA(0x1B0B3B); $0.color = RGBA(0xF2EAFF); $0.highlightColor = RGBA(0xB6FF3C); $0.animation = .bounce; $0.wordsPerLine = 3; $0.charactersPerLine = 14 },
        make("Podcast") { $0.size = 76; $0.background = RGBA(0x101014, 0.78); $0.highlightColor = RGBA(0xFFB454); $0.wordsPerLine = 5; $0.charactersPerLine = 22 },
        make("Cinematic") { $0.font = "Georgia"; $0.weight = 0; $0.size = 62; $0.shadow = 12; $0.letterSpacing = 1.5; $0.highlight = .none; $0.wordsPerLine = 7; $0.charactersPerLine = 28; $0.position = 0.71 },
        make("Punchy") { $0.weight = 0.62; $0.size = 150; $0.uppercase = true; $0.outline = 16; $0.animation = .pop; $0.highlight = .none; $0.wordsPerLine = 1; $0.charactersPerLine = 12; $0.lines = 1 },
        make("Clean White") { $0.color = RGBA(0x111114); $0.background = RGBA(0xFFFFFF, 0.96); $0.size = 74; $0.highlightColor = RGBA(0xE23B4E); $0.wordsPerLine = 4; $0.charactersPerLine = 20 },
        make("Neon") { $0.size = 92; $0.color = RGBA(0xEFFFFE); $0.shadow = 26; $0.shadowColor = RGBA(0x00E5FF, 1); $0.highlightColor = RGBA(0xFF5CF4) },
        make("Gradient") { $0.weight = 0.56; $0.size = 102; $0.uppercase = true; $0.color = RGBA(0xFFF1A8); $0.gradient = RGBA(0xFF7A3D); $0.outline = 12; $0.highlight = .scale; $0.animation = .pop; $0.wordsPerLine = 3; $0.charactersPerLine = 14 },
        make("Word Pop") { $0.weight = 0.56; $0.size = 100; $0.outline = 12; $0.highlight = .reveal; $0.animation = .none; $0.wordsPerLine = 3; $0.charactersPerLine = 16 },
        make("Highlighted Phrases") { $0.size = 88; $0.highlight = .box; $0.outline = 6; $0.highlightColor = RGBA(0x7A4DFF); $0.wordsPerLine = 3; $0.charactersPerLine = 17 },
        make("Professional Interview") { $0.font = "Helvetica Neue"; $0.weight = 0.3; $0.size = 58; $0.background = RGBA(0x0B1524, 0.85); $0.highlight = .none; $0.wordsPerLine = 7; $0.charactersPerLine = 30; $0.position = 0.71 },
    ]
    /// Talk gets small, quiet captions. Play gets loud ones.
    public static func suited(to f: ContentFocus) -> CaptionStyle { preset(f == .conversation ? "Conversation" : f == .gaming ? "Gaming" : "Bold Pop") ?? boldPop }
    public static func preset(_ name: String) -> CaptionStyle? { presets.first { $0.name.caseInsensitiveCompare(name) == .orderedSame } }
}
