import Foundation

/// How briskly a clip is edited: what is cut out, and how often the view changes. The words and their order never change.
public enum EditingSpeed: String, Codable, CaseIterable, Sendable {
    case recorded = "As recorded", fast = "Fast", balanced = "Balanced", slow = "Slow", cinematic = "Cinematic"

    public var about: String {
        switch self {
        case .recorded: "Nothing cut out, and the view only follows the action"
        case .fast: "Pauses and um cut out, a new view every few seconds"
        case .balanced: "Long pauses shortened, a new view now and then"
        case .slow: "Nothing cut out, a new view every ten seconds or so"
        case .cinematic: "Nothing cut out, the view glides slowly in and out"
        }
    }
    public func apply(to s: inout ExportSettings) {
        s.extras.trims = self == .fast; s.tighten = self == .fast || self == .balanced
        (s.pulse, s.beat, s.glide) = switch self { case .recorded: (0, nil, nil); case .fast: (1, 2.2, nil); case .balanced: (0.6, 5, nil); case .slow: (0.5, 9, nil); case .cinematic: (0.8, 7, true) }
    }
    /// Which one the settings amount to. Nil when they were set by hand or taken from another video.
    public static func of(_ s: ExportSettings) -> EditingSpeed? {
        allCases.first { var t = s; $0.apply(to: &t); return t.pulse == s.pulse && t.beat == s.beat && t.glide == s.glide && t.tighten == s.tighten && t.extras.trims == s.extras.trims }
    }
}

extension ReferenceDNA {
    /// Gives clips cut from another recording the look of this reference: lettering, colour, pace and kind of music.
    /// The recording itself, its words and their order stay as they are.
    public func dress(_ s: inout ExportSettings, keeping: Set<Trait> = Set(Trait.allCases)) {
        if keeping.contains(.typography), let t = type {
            let dark = Director.light(t.color) < 0.4, words = min(12, max(1, t.words))
            var c = CaptionStyle(name: "Reference")
            // A caption has to stay readable over moving footage, so its size stays within what captions use.
            c.font = t.font; c.weight = t.weight; c.size = min(128, max(52, t.size)); c.uppercase = t.uppercase; c.color = t.color; c.alignment = t.alignment
            c.position = min(0.74, max(0.5, t.y)); c.lineSpacing = min(1.5, max(1.05, t.lineSpacing)); c.highlight = t.builds ? .reveal : .none; c.animation = t.builds || t.seconds < 1.2 ? .none : .fade
            c.lines = words > 4 ? 2 : 1; c.wordsPerLine = max(1, Int((Double(words) / Double(c.lines)).rounded(.up))); c.charactersPerLine = max(8, min(30, Int(0.86 * 1080 / (c.size * (t.uppercase ? 0.68 : 0.56)))))
            if t.backing { c.background = dark ? RGBA(0xFFFFFF, 0.92) : RGBA(0x000000, 0.66) } else { c.outline = c.size * 0.07; c.outlineColor = dark ? RGBA(0xFFFFFF, 0.9) : RGBA(0x000000, 0.75); c.shadow = dark ? 0 : 14 }
            s.style = c; s.automaticLook = false
            var h = s.title; h.name = "Reference"; h.font = t.font; h.weight = max(t.weight, 0.23); h.uppercase = t.uppercase; h.color = t.color
            h.size = min(92, max(64, t.size)); h.backing = t.backing ? .lines : .none; h.backingColor = dark ? RGBA(0xFFFFFF, 0.95) : RGBA(0x000000, 0.72); h.lineSpacing = t.backing ? 1.52 : 1.18
            h.outline = t.backing ? 0 : h.size * 0.07; h.outlineColor = c.outlineColor; h.shadow = t.backing || dark ? 0 : 14; h.animation = t.seconds < 1.2 ? .none : .fade
            s.title = h; s.automaticTitle = false
        }
        if keeping.contains(.grading) { s.grade = style(.closely, keeping: [.grading]).grade }
        if keeping.contains(.rhythm) {
            let glides = camera.motion == .pushIn || camera.motion == .pullOut
            s.extras.trims = rhythm.shot < 2.2; s.tighten = rhythm.shot < 5
            // A video in one long shot is not cut up.
            s.pulse = rhythm.changes.isEmpty && !glides ? 0 : 0.8; s.beat = s.pulse > 0 ? min(15, max(2, rhythm.shot)) : nil; s.glide = glides && rhythm.transition != .cut ? true : nil
        }
        if keeping.contains(.music), let m = sound { s.musicFile = nil; s.music = m.music >= 0.2 ? m.mood : nil; s.musicLevel = m.speech > 0.15 ? 0.4 : 0.55 }
    }
}
