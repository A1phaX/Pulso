import CoreGraphics
import CoreImage
import Foundation
import Vision

/// The creative identity of a video, measured from its picture and sound. It holds numbers and names, never a frame or a sound
/// of the video itself, so a style can be reused without copying anyone's work.
public struct ReferenceDNA: Codable, Hashable, Sendable {
    public var name = "", duration = 0.0, width = 0, height = 0
    public var background = Background(), colour = Colour(), camera = Camera(), rhythm = Rhythm()
    public var people = People(), type: Typography?, sound: Sound?

    public struct Background: Codable, Hashable, Sendable {
        /// What Apple's picture classifier sees most, strongest first.
        public var seen: [String] = []
        public var scene = Backdrop.Scene.mist
        /// Average change between moments in one shot, 0 for a still picture.
        public var movement = 0.0
    }
    public struct Colour: Codable, Hashable, Sendable {
        public var palette = Palette(0x202020, 0x202020, 0x808080, 0x101010)
        /// All 0...1 except warmth, which runs from -1 cool to 1 warm.
        public var brightness = 0.5, contrast = 0.5, saturation = 0.5, warmth = 0.0, corners = 0.0
    }
    public struct Camera: Codable, Hashable, Sendable {
        /// Share of the picture the view grows (zoom) or travels in a second.
        public var zoom = 0.0, across = 0.0, down = 0.0
        public var motion: Motion { abs(zoom) > 0.008 ? (zoom > 0 ? .pushIn : .pullOut) : abs(across) > 0.012 ? (across > 0 ? .panRight : .panLeft) : abs(down) > 0.012 ? .rise : max(abs(zoom), abs(across), abs(down)) < 0.003 ? .still : .drift }
    }
    public struct Rhythm: Codable, Hashable, Sendable {
        public var cuts: [Double] = [], fades: [Double] = [], dips: [Double] = []
        public var changes: [Double] { (cuts + fades + dips).sorted() }
        public var shot = 0.0
        public var transition: Transition { cuts.count >= fades.count + dips.count ? .cut : dips.count > fades.count ? .dip : .dissolve }
        public var pace: String { shot < 2.2 ? "Fast" : shot < 5 ? "Balanced" : "Slow" }
    }
    public struct People: Codable, Hashable, Sendable { public var share = 0.0, size = 0.0, x = 0.5, y = 0.5 }
    public struct Typography: Codable, Hashable, Sendable {
        public var font = "Helvetica Neue", weight = 0.0
        /// How closely the measured letters match that font, 0...1.
        public var match = 0.0
        /// Pixels on a 1080-wide canvas, as in `TextLook`.
        public var size = 60.0
        public var uppercase = false, color = RGBA(0xFFFFFF), backing = false
        public var x = 0.5, y = 0.5, measure = 0.8, lineSpacing = 1.3
        public var alignment = CaptionStyle.Alignment.center
        public var words = 6, seconds = 2.0
        /// Words are added one after another instead of arriving together.
        public var builds = false
        /// Share of the video with text on screen.
        public var share = 0.0
    }
    public struct Sound: Codable, Hashable, Sendable {
        public var music = 0.0, speech = 0.0
        public var instruments: [String] = []
        public var tempo: Double?, brightness = 0.0, energy = -20.0, range = 0.0, quiet = 0.0
        /// How many picture changes fall on a beat or accent, and how many would by chance.
        public var onBeat: Double?, chance = 0.0
        public var mood = MusicMood.cinematic
    }
    public init() {}

    // MARK: In words

    public var report: [(String, String)] {
        func name(_ c: RGBA) -> String { Self.colourName(c) }
        var out: [(String, String)] = []
        let p = colour.palette
        out.append(("Background", (background.seen.isEmpty ? "No clear subject" : background.seen.prefix(3).joined(separator: ", ").capitalizedFirst) + (background.movement < 0.004 ? ", still" : background.movement < 0.02 ? ", moving slowly" : ", moving a lot")))
        var tones: [String] = []; for c in [p.top, p.bottom, p.glow, p.near].map(name) where !tones.contains(c) { tones.append(c) }
        out.append(("Colours", tones.joined(separator: ", ").capitalizedFirst))
        out.append(("Colour grading", [colour.brightness < 0.3 ? "dark" : colour.brightness > 0.62 ? "bright" : "medium light", colour.contrast > 0.27 ? "strong contrast" : colour.contrast < 0.15 ? "soft contrast" : "normal contrast", colour.saturation < 0.12 ? "almost no colour" : colour.saturation < 0.28 ? "muted" : colour.saturation > 0.5 ? "vivid" : "natural colour", colour.warmth > 0.12 ? "warm" : colour.warmth < -0.12 ? "cool" : "neutral", colour.corners > 0.12 ? "darkened corners" : nil].compactMap { $0 }.joined(separator: ", ").capitalizedFirst))
        out.append(("Camera", ["still": "Still", "pushIn": "Slowly moves in", "pullOut": "Slowly moves out", "panLeft": "Travels left", "panRight": "Travels right", "rise": "Travels up or down", "drift": "Barely drifts"][camera.motion.rawValue] ?? ""))
        out.append(("Pacing", "\(rhythm.pace), a new shot about every \(String(format: rhythm.shot < 10 ? "%.1f" : "%.0f", rhythm.shot)) seconds"))
        out.append(("Transitions", rhythm.changes.isEmpty ? "None" : ["cut": "Hard cuts", "dissolve": "Soft fades", "dip": "Fades through black"][rhythm.transition.rawValue]! + ", \(rhythm.changes.count) in \(Int(duration)) seconds"))
        out.append(("People", people.share < 0.1 ? "None" : "On screen \(Int(people.share * 100))% of the time" + (people.size > 0.25 ? ", close" : people.size > 0.12 ? ", from the chest up" : ", at a distance")))
        if let t = type {
            let heavy = t.weight >= 0.5 ? "very bold" : t.weight >= 0.25 ? "bold" : t.weight <= -0.2 ? "light" : "regular"
            out.append(("Typography", "\(t.match > 0.55 ? "Close to" : "Roughly like") \(t.font), \(heavy), \(name(t.color))\(t.uppercase ? ", all capitals" : "")\(t.backing ? ", on a panel" : ""), size \(Int(t.size)) of 1080"))
            out.append(("Text position", (t.y < 0.33 ? "Upper part" : t.y > 0.62 ? "Lower part" : "Middle") + ", " + (t.alignment == .center ? "centred" : t.alignment == .left ? "aligned left" : "aligned right")))
            out.append(("Text timing", "About \(t.words) \(t.words == 1 ? "word" : "words") at a time for \(String(format: "%.1f", t.seconds)) seconds" + (t.builds ? ", added word by word" : "")))
        } else { out.append(("Typography", "No text found")) }
        if let s = sound {
            out.append(("Music", s.music < 0.2 ? "None heard" : (s.tempo.map { "About \(Int($0)) beats a minute" } ?? "No steady beat") + (s.instruments.isEmpty ? "" : ", with \(s.instruments.joined(separator: ", "))") + ", closest to PULSO's \(s.mood.rawValue) music"))
            out.append(("Voice", s.speech > 0.5 ? "Speech most of the time" : s.speech > 0.15 ? "Some speech" : "No speech"))
            if let b = s.onBeat { out.append(("Changes on the beat", b > s.chance + 0.2 ? "\(Int(b * 100))% of picture changes, by design" : "Not deliberately")) }
        } else { out.append(("Sound", "None")) }
        return out
    }
    static func colourName(_ c: RGBA) -> String {
        let (h, s, v) = Look.hsv(c)
        if v < 0.13 { return "black" }; if s < 0.12 { return v > 0.85 ? "white" : v > 0.5 ? "light grey" : "dark grey" }
        let base = switch h { case ..<15, 345...: "red"; case ..<42: s < 0.6 || v < 0.55 ? "brown" : "orange"; case ..<70: "yellow"; case ..<165: "green"; case ..<200: "teal"; case ..<255: "blue"; case ..<290: "purple"; default: "pink" }
        return (v < 0.4 ? "dark " : v > 0.8 && s < 0.45 ? "pale " : "") + base
    }

    // MARK: Using it

    /// What can be kept from a reference, each on its own.
    public enum Trait: String, Codable, CaseIterable, Sendable { case typography = "Typography", background = "Background", music = "Music", grading = "Colour grading", transitions = "Transitions", rhythm = "Editing rhythm", animation = "Animation", mood = "Overall mood" }
    public enum Direction: String, Codable, CaseIterable, Sendable {
        case closely = "Closely recreate the style", similar = "A similar version", cinematic = "More cinematic", minimalist = "Minimalist", modern = "Modern", different = "Something completely different"
        /// What each one keeps unless the person says otherwise.
        public var keeps: Set<Trait> {
            switch self { case .closely: Set(Trait.allCases); case .similar: [.typography, .grading, .rhythm, .transitions, .mood, .music]; case .cinematic: [.typography, .background, .rhythm]; case .minimalist: [.typography, .grading, .music]; case .modern: [.grading, .music, .rhythm]; case .different: [.mood] }
        }
    }

    /// The nearest of PULSO's own styles, which fills in whatever is not kept.
    var nearest: CreativeStyle {
        func far(_ s: CreativeStyle) -> Double {
            var d = abs(log(max(0.5, min(20, rhythm.shot)) / s.shot)) + (s.transition == rhythm.transition ? 0 : 0.4) + (s.mood == sound?.mood ? 0 : 0.5)
            d += abs(1 - (colour.saturation / 0.35) - (1 - s.grade.saturation)) * 0.5 + abs(colour.warmth - s.grade.warmth) * 0.5
            if s.scenes.contains(background.scene) { d -= 0.5 }
            if let t = type { d += abs(Double(t.words - s.words)) / 10 + abs(t.weight - s.look.weight) * 0.8 }
            return d
        }
        return CreativeStyle.all.min { far($0) < far($1) } ?? CreativeStyle.all[0]
    }

    public var nearestName: String { nearest.name }

    public func style(_ direction: Direction = .closely, keeping: Set<Trait>? = nil) -> CreativeStyle {
        let keep = keeping ?? direction.keeps, near = nearest
        var s: CreativeStyle = switch direction {
        case .closely, .similar: near
        case .cinematic: CreativeStyle.named("Cinematic")!
        case .minimalist: CreativeStyle.named("Minimalist")!
        case .modern: CreativeStyle.named("Modern")!
        case .different: CreativeStyle.all.filter { $0.name != near.name && $0.transition != near.transition && $0.scenes[0] != near.scenes[0] }.max { abs($0.shot - near.shot) < abs($1.shot - near.shot) } ?? near
        }
        let ground = s
        if keep.contains(.typography), let t = type {
            let animation = (s.look.animation, s.look.enter, s.look.leave)
            s.look = .make { l in
                l.font = t.font; l.weight = t.weight; l.size = min(150, max(44, t.size)); l.uppercase = t.uppercase; l.color = t.color; l.position = min(0.68, max(0.2, t.y)); l.alignment = t.alignment
                l.measure = min(0.88, max(0.5, t.measure)); l.lineSpacing = min(1.6, max(1.05, t.lineSpacing)); l.shadow = t.backing ? 0 : 18
                if t.backing { l.backing = .bar; l.backingColor = Director.light(t.color) > 0.4 ? RGBA(0x000000, 0.7) : RGBA(0xFFFFFF, 0.92) }
                (l.animation, l.enter, l.leave) = animation
            }
            s.words = min(16, max(1, t.words))
        }
        if keep.contains(.animation), let t = type { s.look.animation = t.builds ? .words : t.seconds < 1.2 ? .none : .fade; s.look.enter = min(0.8, max(0.1, t.seconds * 0.2)); s.look.leave = min(0.5, max(0.05, t.seconds * 0.12)) }
        if keep.contains(.background) { s.scenes = [background.scene] + ground.scenes.filter { $0 != background.scene }.prefix(1); s.palettes = [colour.palette] }
        else if keep.contains(.grading) { s.palettes = [colour.palette] }
        if keep.contains(.grading) {
            // The palette already carries the colours of drawn backgrounds, so this mostly shapes the person's own pictures.
            s.grade = Grade("Reference", brightness: max(-0.12, min(0.06, (colour.brightness - 0.42) * 0.3)), contrast: max(0.9, min(1.25, 1 + (colour.contrast - 0.2) * 0.9)), saturation: colour.saturation < 0.06 ? 0 : max(0.4, min(1.35, 0.55 + colour.saturation * 1.3)), warmth: max(-0.6, min(0.6, colour.warmth)), vignette: min(0.8, colour.corners * 2.2), grain: ground.grade.grain * 0.5, fade: 0)
        }
        if keep.contains(.transitions), !rhythm.changes.isEmpty { s.transition = rhythm.transition; s.transitionTime = rhythm.transition == .cut ? 0 : 0.8 }
        if keep.contains(.rhythm) { s.shot = max(1, min(15, rhythm.shot)); if let t = type { s.reading = max(0.22, min(0.7, t.seconds / Double(max(1, t.words)))) } }
        if keep.contains(.rhythm) || keep.contains(.mood) { s.motions = camera.motion == .still ? [.still] : [camera.motion]; s.movement = camera.motion == .still ? 0 : min(1, max(0.25, max(abs(camera.zoom) * 20, abs(camera.across) * 12, abs(camera.down) * 12))) }
        if keep.contains(.music) || keep.contains(.mood), let m = sound, m.music >= 0.2 { s.mood = m.mood }
        s.name = "Reference"; s.about = "\(direction.rawValue), from \(name.isEmpty ? "a reference video" : name)"
        return s
    }
}
extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
