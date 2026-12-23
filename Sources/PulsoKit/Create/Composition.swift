import Foundation

/// A video put together from parts: shots, words and sound on one timeline. Everything the renderer needs and nothing it has to guess,
/// so a composition can be saved, changed and rendered again with the same result.
public struct Composition: Codable, Hashable, Sendable {
    public var width = 1080, height = 1920, fps = 30
    public var bitrate = 10_000_000
    public var shots: [Shot] = []
    public var texts: [TextCue] = []
    public var grade = Grade.natural
    public var sound = SoundPlan()
    /// Which style and why, in plain words, for the person reviewing it.
    public var style = ""
    public var notes: [String] = []
    public init() {}
    public var duration: Double { shots.map(\.end).max() ?? 0 }
    public var frames: Int { max(1, Int((duration * Double(fps)).rounded())) }
}

/// What a shot shows.
public enum Picture: Codable, Hashable, Sendable {
    case image(URL)
    case video(URL, from: Double)
    case drawn(Backdrop)
}

public enum Motion: String, Codable, CaseIterable, Sendable { case still, pushIn, pullOut, panLeft, panRight, rise, drift }
public enum Transition: String, Codable, CaseIterable, Sendable { case cut, dissolve, dip, slide, zoom }

public struct Shot: Codable, Hashable, Sendable {
    public var picture: Picture
    public var start: Double, end: Double
    public var motion = Motion.pushIn
    /// How much the framing changes over the shot, 0...1.
    public var amount = 0.5
    /// How this shot arrives, and how long that takes.
    public var transition = Transition.cut
    public var transitionTime = 0.0
    public init(_ p: Picture, _ start: Double, _ end: Double, motion: Motion = .pushIn, amount: Double = 0.5, transition: Transition = .cut, transitionTime: Double = 0) {
        picture = p; self.start = start; self.end = end; self.motion = motion; self.amount = amount; self.transition = transition; self.transitionTime = transitionTime
    }
}

/// How words look. Sizes are in pixels on a 1080-wide canvas.
public struct TextLook: Codable, Hashable, Sendable {
    public enum Animation: String, Codable, CaseIterable, Sendable { case none, fade, lines, words, rise, type, grow }
    public enum Backing: String, Codable, CaseIterable, Sendable { case none, bar, card }
    public var font = "Avenir Next", weight = 0.23, italic = false
    public var size = 78.0
    public var uppercase = false
    public var color = RGBA(0xFFFFFF)
    public var alignment = CaptionStyle.Alignment.center
    /// Vertical centre of the block, 0 top to 1 bottom.
    public var position = 0.5
    /// Share of the width the words may use.
    public var measure = 0.8
    public var lineSpacing = 1.3, tracking = 0.0
    public var shadow = 0.0, outline = 0.0
    public var shade = RGBA(0x000000, 0.7)
    public var backing = Backing.none
    public var backingColor = RGBA(0x000000, 0.6)
    public var animation = Animation.fade
    /// Seconds to arrive and to leave.
    public var enter = 0.6, leave = 0.4
    public init() {}
    static func make(_ f: (inout TextLook) -> Void) -> TextLook { var l = TextLook(); f(&l); return l }
}

public struct TextCue: Codable, Hashable, Sendable {
    public var text: String
    public var start: Double, end: Double
    public var look: TextLook
    public init(_ text: String, _ start: Double, _ end: Double, look: TextLook) { self.text = text; self.start = start; self.end = end; self.look = look }
}

/// The sound of a composition. Music is made on this Mac or is a file the person chose.
public struct SoundPlan: Codable, Hashable, Sendable {
    public var music: MusicMood?
    public var musicFile: URL?
    public var musicSeed = 1
    /// Beats a minute. Nil uses the mood's own.
    public var tempo: Double?
    /// 0...1
    public var musicLevel = 0.7
    /// Speech or other sound that carries the video. Music steps back while it is heard.
    public var voice: URL?
    public var voiceLevel = 1.0
    /// Keeps the sound of video shots, at this level.
    public var footage = 0.0
    public var effects: [SoundCue] = []
    public init() {}
    public var isSilent: Bool { music == nil && musicFile == nil && voice == nil && footage == 0 && effects.isEmpty }
}

public struct SoundCue: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case whoosh, impact, riser, tick }
    public var kind: Kind, at: Double, level: Double
    public init(_ kind: Kind, at: Double, level: Double = 0.5) { self.kind = kind; self.at = at; self.level = level }
}

/// A moving background drawn by PULSO, so a video never needs footage nobody has the right to use.
public struct Backdrop: Codable, Hashable, Sendable {
    public enum Scene: String, Codable, CaseIterable, Sendable { case hills, night, sea, mist, bokeh, paper, pattern, shapes, plain }
    public var scene: Scene, palette: Palette, seed: Int
    public init(_ scene: Scene, _ palette: Palette, seed: Int = 1) { self.scene = scene; self.palette = palette; self.seed = seed }
}

public struct Palette: Codable, Hashable, Sendable {
    /// Top and bottom of the sky or page, the light in it, and the nearest, darkest shapes.
    public var top: RGBA, bottom: RGBA, glow: RGBA, near: RGBA
    public init(_ top: UInt32, _ bottom: UInt32, _ glow: UInt32, _ near: UInt32) { self.top = RGBA(top); self.bottom = RGBA(bottom); self.glow = RGBA(glow); self.near = RGBA(near) }
    public init(top: RGBA, bottom: RGBA, glow: RGBA, near: RGBA) { self.top = top; self.bottom = bottom; self.glow = glow; self.near = near }
}
