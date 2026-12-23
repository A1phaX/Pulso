import Foundation

/// A complete way of making a video: type, setting, colour, movement, cutting and music together.
public struct CreativeStyle: Codable, Hashable, Sendable {
    public var name: String, about: String
    public var look: TextLook
    /// Settings it draws on, best first, and the colours for each.
    public var scenes: [Backdrop.Scene], palettes: [Palette]
    public var grade: Grade
    public var motions: [Motion], movement: Double
    public var transition: Transition, transitionTime: Double
    /// Seconds a shot lasts.
    public var shot: Double
    /// Most words on screen at once.
    public var words: Int
    /// Seconds of reading time for each word.
    public var reading: Double
    public var mood: MusicMood
    /// How often an effect may mark a change, 0 never to 1 every time.
    public var effects: Double

    static func make(_ name: String, _ about: String, scenes: [Backdrop.Scene], _ palettes: [Palette], grade: Grade = .natural, motions: [Motion], movement: Double, _ transition: Transition, _ time: Double, shot: Double, words: Int, reading: Double, mood: MusicMood, effects: Double, _ look: (inout TextLook) -> Void) -> CreativeStyle {
        CreativeStyle(name: name, about: about, look: .make(look), scenes: scenes, palettes: palettes, grade: grade, motions: motions, movement: movement, transition: transition, transitionTime: time, shot: shot, words: words, reading: reading, mood: mood, effects: effects)
    }

    public static let all: [CreativeStyle] = [
        make("Cinematic", "Wide landscapes at dusk, serif type and slow fades", scenes: [.hills, .sea, .night], [Palette(0x16202E, 0xC98A5A, 0xFFD2A0, 0x0B1016), Palette(0x0F1B2D, 0x6F8FA6, 0xE6EEF2, 0x070D14)],
             grade: Grade("Cinematic", contrast: 1.08, saturation: 0.86, warmth: 0.12, vignette: 0.55, grain: 0.25), motions: [.pushIn, .panRight, .pushIn, .rise], movement: 0.7, .dissolve, 1.2, shot: 7, words: 10, reading: 0.42, mood: .cinematic, effects: 0.15) { $0.font = "Baskerville"; $0.weight = 0; $0.size = 84; $0.shadow = 24; $0.lineSpacing = 1.32; $0.animation = .lines; $0.enter = 1.0; $0.leave = 0.7 },
        make("Minimalist", "One quiet colour, small type and room to breathe", scenes: [.plain], [Palette(0xF1F1EE, 0xE7E7E2, 0xFFFFFF, 0x1B1B1A), Palette(0x1C1D1F, 0x17181A, 0x2A2C2F, 0xF4F4F2)],
             motions: [.still], movement: 0, .dissolve, 0.6, shot: 12, words: 8, reading: 0.42, mood: .minimalist, effects: 0) { $0.font = "Helvetica Neue"; $0.weight = 0; $0.size = 62; $0.alignment = .left; $0.measure = 0.74; $0.lineSpacing = 1.36; $0.animation = .fade; $0.enter = 0.8 },
        make("Documentary", "Plain statements low on the frame, as in a film", scenes: [.hills, .mist, .sea], [Palette(0x8C9AA0, 0xC9CCC4, 0xF2F0E6, 0x2A3230), Palette(0x5F6B70, 0xA9A79B, 0xE8E2D2, 0x1E2322)],
             grade: Grade("Documentary", contrast: 1.03, saturation: 0.74, vignette: 0.25), motions: [.panRight, .panLeft, .pushIn], movement: 0.55, .cut, 0, shot: 5.5, words: 12, reading: 0.38, mood: .documentary, effects: 0) { $0.font = "Gill Sans"; $0.weight = 0.2; $0.size = 64; $0.position = 0.70; $0.alignment = .left; $0.measure = 0.84; $0.backing = .bar; $0.backingColor = RGBA(0x101412, 0.82); $0.lineSpacing = 1.62; $0.animation = .lines; $0.enter = 0.45 },
        make("Modern", "Bold flat shapes, tight sans type and sliding changes", scenes: [.shapes], [Palette(0xF4EFE6, 0xF4EFE6, 0xFF5B2E, 0x1F3BFF), Palette(0x10233F, 0x10233F, 0xF6C945, 0x2E6BE6), Palette(0xDDF3E4, 0xDDF3E4, 0x0E8F62, 0x0B2E24)],
             motions: [.drift], movement: 0.6, .slide, 0.45, shot: 3.2, words: 7, reading: 0.34, mood: .professional, effects: 0.5) { $0.font = "Avenir Next"; $0.weight = 0.56; $0.size = 104; $0.alignment = .left; $0.measure = 0.84; $0.lineSpacing = 1.06; $0.tracking = -1.5; $0.animation = .rise; $0.enter = 0.4; $0.leave = 0.15 },
        make("Dramatic", "Near darkness, one phrase at a time and heavy hits", scenes: [.mist, .night, .hills], [Palette(0x0A0708, 0x3A0F10, 0xB8322A, 0x050304), Palette(0x07090D, 0x1B2A3D, 0x7FA6C9, 0x030406)],
             grade: Grade("Dramatic", brightness: -0.03, contrast: 1.22, saturation: 0.9, vignette: 0.85, grain: 0.3), motions: [.pushIn], movement: 1, .dip, 0.7, shot: 4, words: 5, reading: 0.46, mood: .dramatic, effects: 0.7) { $0.font = "Bodoni 72"; $0.weight = 0.4; $0.size = 128; $0.uppercase = true; $0.lineSpacing = 1.1; $0.tracking = 2; $0.shadow = 30; $0.animation = .grow; $0.enter = 0.5; $0.leave = 0.3 },
        make("Vintage", "Aged paper, typewriter letters and film grain", scenes: [.paper], [Palette(0xE9D9B6, 0xD6BE90, 0xF6EBD0, 0x5A4426), Palette(0xDDD2BE, 0xC4B196, 0xF1E7D4, 0x4B3B2A)],
             grade: Grade("Vintage", contrast: 0.97, saturation: 0.75, warmth: 0.3, vignette: 0.45, grain: 0.7, fade: 0.05), motions: [.drift], movement: 0.35, .cut, 0, shot: 9, words: 12, reading: 0.44, mood: .comedy, effects: 0) { $0.font = "American Typewriter"; $0.weight = 0; $0.size = 68; $0.color = RGBA(0x2E2114); $0.alignment = .left; $0.measure = 0.78; $0.lineSpacing = 1.5; $0.animation = .type; $0.leave = 0.25 },
        make("Aesthetic", "Soft light, thin elegant letters and floating movement", scenes: [.bokeh, .mist, .sea], [Palette(0xF0C9C2, 0xC59BB0, 0xFFF1E6, 0x8A6A8E), Palette(0xB9CBD9, 0x8FA0C0, 0xFFF6EC, 0x5C6A94)],
             grade: Grade("Aesthetic", brightness: 0.02, contrast: 0.92, saturation: 0.88, warmth: 0.1, grain: 0.2, fade: 0.05), motions: [.drift, .rise], movement: 0.6, .dissolve, 1.0, shot: 6, words: 9, reading: 0.42, mood: .peaceful, effects: 0) { $0.font = "Didot"; $0.weight = 0; $0.italic = true; $0.size = 86; $0.color = RGBA(0x40304E); $0.lineSpacing = 1.36; $0.animation = .words; $0.enter = 0.8; $0.leave = 0.6 },
        make("Professional", "Clear, steady and easy to trust", scenes: [.plain, .shapes], [Palette(0x0E2438, 0x123A55, 0x2F7FA8, 0xF2F7FA), Palette(0xF7F9FA, 0xE6ECEF, 0x1C6E8C, 0x10212B)],
             motions: [.pushIn], movement: 0.3, .dissolve, 0.4, shot: 5, words: 11, reading: 0.36, mood: .professional, effects: 0.2) { $0.font = "Avenir Next"; $0.weight = 0.3; $0.size = 74; $0.alignment = .left; $0.measure = 0.84; $0.lineSpacing = 1.26; $0.animation = .lines; $0.enter = 0.4; $0.leave = 0.25 },
        make("Energetic", "Huge condensed words that hit with the beat", scenes: [.shapes, .bokeh], [Palette(0xFFD400, 0xFFD400, 0xFF2D55, 0x141414), Palette(0x141414, 0x141414, 0x00E08A, 0xFF3D3D), Palette(0xFF4B1F, 0xFF4B1F, 0xFFE04B, 0x1A0B3D)],
             grade: Grade("Energetic", contrast: 1.1, saturation: 1.25), motions: [.pushIn, .pullOut], movement: 1, .zoom, 0.22, shot: 1.9, words: 3, reading: 0.30, mood: .energetic, effects: 0.6) { $0.font = "Avenir Next Condensed"; $0.weight = 0.62; $0.size = 190; $0.uppercase = true; $0.lineSpacing = 0.96; $0.tracking = -2; $0.measure = 0.88; $0.animation = .grow; $0.enter = 0.16; $0.leave = 0.06 },
        make("Emotional", "Warm light over water and words that arrive one by one", scenes: [.sea, .bokeh, .hills], [Palette(0x39304F, 0xE39A7B, 0xFFD9B0, 0x1C1830), Palette(0x2A3A55, 0xC9A08C, 0xFFE3C2, 0x141C2C)],
             grade: Grade("Emotional", contrast: 1.02, saturation: 0.95, warmth: 0.25, vignette: 0.35), motions: [.pushIn, .drift], movement: 0.6, .dissolve, 1.1, shot: 7, words: 9, reading: 0.46, mood: .emotional, effects: 0) { $0.font = "Palatino"; $0.weight = 0; $0.size = 82; $0.shadow = 20; $0.lineSpacing = 1.34; $0.animation = .words; $0.enter = 0.7; $0.leave = 0.6 },
        make("Dark", "Night sky, quiet light letters and depth", scenes: [.night, .mist, .hills], [Palette(0x05070F, 0x16213A, 0x6E86B8, 0x02030A), Palette(0x070707, 0x1C1C1F, 0x7E7E86, 0x020202)],
             grade: Grade("Dark", brightness: -0.02, contrast: 1.12, saturation: 0.8, vignette: 0.7, grain: 0.3), motions: [.pushIn, .rise], movement: 0.6, .dissolve, 1.0, shot: 7, words: 9, reading: 0.43, mood: .ambient, effects: 0.1) { $0.font = "Avenir Next"; $0.weight = -0.2; $0.size = 74; $0.color = RGBA(0xE9ECF4); $0.lineSpacing = 1.44; $0.tracking = 1.5; $0.shadow = 18; $0.animation = .fade; $0.enter = 1.1; $0.leave = 0.7 },
        make("Natural", "Morning hills, green and gold, honest type", scenes: [.hills, .sea, .mist], [Palette(0xA9CFE0, 0xF3E3B8, 0xFFF3CF, 0x24462F), Palette(0xBFD9CF, 0xE9E6C2, 0xFFF8DC, 0x2F4A2C)],
             grade: Grade("Natural light", contrast: 1.02, saturation: 1.08, warmth: 0.1), motions: [.rise, .panRight, .pushIn], movement: 0.6, .dissolve, 0.8, shot: 6, words: 10, reading: 0.4, mood: .peaceful, effects: 0) { $0.font = "Optima"; $0.weight = 0.4; $0.size = 82; $0.color = RGBA(0x1D3324); $0.lineSpacing = 1.3; $0.animation = .lines; $0.enter = 0.7; $0.leave = 0.5 },
    ]
    /// Calm geometry for sacred and reflective words. Chosen by the director, and available by name.
    public static let reverent = make("Reverent", "Geometric ornament, still type and no music unless asked", scenes: [.pattern, .night, .hills], [Palette(0x0C2A2A, 0x123F3C, 0xD9B870, 0x061615), Palette(0x141B33, 0x24305A, 0xE2C68A, 0x0A0E1C)],
        grade: Grade("Reverent", contrast: 1.05, saturation: 0.95, vignette: 0.55), motions: [.drift, .pushIn], movement: 0.4, .dissolve, 1.2, shot: 9, words: 12, reading: 0.5, mood: .ambient, effects: 0) { $0.font = "Palatino"; $0.weight = 0; $0.size = 80; $0.color = RGBA(0xFBF6E9); $0.shadow = 18; $0.lineSpacing = 1.4; $0.animation = .lines; $0.enter = 1.1; $0.leave = 0.8 }
    public static func named(_ n: String) -> CreativeStyle? { (all + [reverent]).first { $0.name.caseInsensitiveCompare(n) == .orderedSame } }
}
