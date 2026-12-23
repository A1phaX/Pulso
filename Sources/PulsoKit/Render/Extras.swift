import CoreImage
import CoreText
import Foundation
import ImageIO

/// What an editor adds by hand and a channel wants on every clip.
public struct Extras: Codable, Hashable, Sendable {
    public enum Bleep: String, Codable, CaseIterable, Sendable { case off, tone, mute }
    public enum Corner: String, Codable, CaseIterable, Sendable { case topLeft = "Top left", topRight = "Top right", bottomLeft = "Bottom left", bottomRight = "Bottom right" }
    /// Cuts short pauses, "um" and words said twice.
    public var trims = false
    public var bleep = Bleep.off
    /// The person's own list. Nil uses the usual one.
    public var badWords: [String]?
    /// Less background noise, 0 none to 1 strong.
    public var clean = 0.0
    public var logo: URL?, corner = Corner.topRight
    /// Share of the picture's width.
    public var logoSize = 0.16, logoOpacity = 0.9
    /// A picture or short video after the clip.
    public var outro: URL?
    /// A fitting emoji now and then, and key words that keep their colour.
    public var emoji = false
    /// Moves in when people react.
    public var punch = false
    /// Where the player's camera is in the recording, when the person points it out. Origin top left.
    public var box: CGRect?
    public var share = 0.36, below = false
    /// The language captions are shown in, when it is not the one spoken.
    public var translate: String?
    /// Each speaker's words in a colour of their own.
    public var voices = false
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self); self.init()
        trims = c.get(.trims, false); bleep = c.get(.bleep, .off); badWords = c.get(.badWords, nil); clean = c.get(.clean, 0); logo = c.get(.logo, nil); corner = c.get(.corner, .topRight); logoSize = c.get(.logoSize, logoSize); logoOpacity = c.get(.logoOpacity, logoOpacity)
        outro = c.get(.outro, nil); emoji = c.get(.emoji, false); punch = c.get(.punch, false); box = c.get(.box, nil); share = c.get(.share, share); below = c.get(.below, false); translate = c.get(.translate, nil); voices = c.get(.voices, false)
    }

    // MARK: Words not to be heard

    public static let usualBadWords = ["fuck", "motherfuck", "shit", "bullshit", "bitch", "cunt", "asshole", "dick", "dickhead", "pussy", "bastard", "whore", "slut", "nigger", "nigga", "faggot", "fag", "retard"]
    /// The word itself or one of its usual endings, so "Dickens" and "shiitake" stay.
    func isBad(_ w: String) -> Bool {
        guard bleep != .off else { return false }
        let w = w.lowercased().filter(\.isLetter)
        return (badWords ?? Self.usualBadWords).contains { b in let b = b.lowercased(); return w == b || (w.hasPrefix(b) && ["s", "es", "ed", "er", "ers", "in", "ing", "y", "ty", "ting", "ter", "head", "ass"].contains(String(w.dropFirst(b.count)))) }
    }
    static func mask(_ t: String) -> String {
        var first = true; return String(t.map { c in guard c.isLetter else { return c }; defer { first = false }; return first ? c : "*" })
    }
    public func masked(_ t: String) -> String { bleep == .off ? t : t.split(separator: " ", omittingEmptySubsequences: false).map { isBad(String($0)) ? Self.mask(String($0)) : String($0) }.joined(separator: " ") }

    // MARK: Emoji

    static let pictures: [String: String] = ["money": "💰", "dollars": "💵", "million": "💰", "billion": "💰", "rich": "🤑", "fire": "🔥", "hot": "🥵", "cold": "🥶", "car": "🚗", "cars": "🚗", "bike": "🚲", "win": "🏆", "won": "🏆", "winner": "🏆", "champion": "🏆", "dead": "💀", "died": "💀", "kill": "💀", "killed": "💀", "scared": "😱", "scary": "😱", "horror": "😱", "ghost": "👻", "love": "❤️", "heart": "❤️", "laugh": "😂", "funny": "😂", "crying": "😭", "cry": "😭", "crazy": "🤯", "insane": "🤯", "brain": "🧠", "smart": "🧠", "idea": "💡", "think": "🤔", "eat": "🍽️", "food": "🍔", "pizza": "🍕", "coffee": "☕️", "water": "💧", "sleep": "😴", "tired": "😴", "phone": "📱", "camera": "📷", "game": "🎮", "gaming": "🎮", "music": "🎵", "song": "🎵", "run": "🏃", "running": "🏃", "fast": "⚡️", "speed": "⚡️", "time": "⏰", "late": "⏰", "police": "🚓", "cops": "🚓", "house": "🏠", "home": "🏠", "dog": "🐶", "cat": "🐱", "monkey": "🐒", "robot": "🤖", "robots": "🤖", "gun": "🔫", "bomb": "💣", "explosion": "💥", "boom": "💥", "king": "👑", "queen": "👑", "book": "📚", "school": "🏫", "world": "🌍", "plane": "✈️", "strong": "💪", "muscle": "💪", "angry": "😡", "mad": "😡", "secret": "🤫", "party": "🎉", "birthday": "🎂", "eyes": "👀", "look": "👀", "football": "⚽️", "goal": "⚽️", "basketball": "🏀", "star": "⭐️", "snake": "🐍", "fish": "🐟", "baby": "👶", "doctor": "👨‍⚕️", "sick": "🤒", "rocket": "🚀", "space": "🚀", "sun": "☀️", "rain": "🌧️", "snow": "❄️", "stop": "✋", "money's": "💰"]
    /// At most one for every four seconds, and never the same twice in a row.
    static func emojis(_ blocks: [CaptionBlock]) -> [Int: String] {
        var out: [Int: String] = [:], last = -9.0, was = ""
        for (i, b) in blocks.enumerated() where b.start - last >= 4 { if let e = b.words.lazy.compactMap({ pictures[$0.bare] }).first, e != was { out[i] = e; last = b.start; was = e } }
        return out
    }
    static func isKey(_ w: Word) -> Bool { let b = w.bare; return Highlighter.striking.contains(b) || pictures[b] != nil || b.contains(where: \.isNumber) }

    // MARK: Logo

    func logoImage(_ out: CGRect) -> CIImage? {
        guard let logo, let i = CIImage(contentsOf: logo, options: [.applyOrientationProperty: true]), i.extent.width > 1, i.extent.height > 1 else { return nil }
        let r = place(i.extent.size, out), k = r.width / i.extent.width
        return i.transformed(by: CGAffineTransform(translationX: -i.extent.minX, y: -i.extent.minY)).transformed(by: CGAffineTransform(scaleX: k, y: k)).transformed(by: CGAffineTransform(translationX: r.minX, y: r.minY))
            .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: logoOpacity, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: logoOpacity, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: logoOpacity, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: logoOpacity)])
    }
    /// Clear of the buttons and text that apps put along the bottom and the right. Origin bottom left.
    public func place(_ s: CGSize, _ out: CGRect) -> CGRect {
        let w = out.width * logoSize, h = min(out.height * 0.16, w * s.height / max(1, s.width)), ww = h * s.width / max(1, s.height), dx = out.width * 0.05
        let left = corner == .topLeft || corner == .bottomLeft, top = corner == .topLeft || corner == .topRight
        return CGRect(x: left ? out.minX + dx : out.maxX - dx - ww, y: top ? out.maxY - out.height * 0.07 - h : out.minY + out.height * 0.21, width: ww, height: h)
    }

    /// Joins the clip and what comes after it. Runs after the checks, which look at the clip itself.
    static func append(_ outro: URL, to clip: URL, _ s: ExportSettings) async throws {
        let m = try await probe(clip), o = try? await probe(outro), moving = (o?.duration ?? 0) > 0.5 && !["png", "jpg", "jpeg", "heic", "webp", "tiff"].contains(outro.pathExtension.lowercased())
        guard FileManager.default.fileExists(atPath: outro.path) else { throw PulsoError("The outro \(outro.lastPathComponent) is no longer there.") }
        let long = moving ? min(12, o!.duration) : 2.5, w = s.size.width, h = s.size.height, sound = moving && o!.hasAudio
        let tmp = clip.deletingLastPathComponent().appending(path: ".joining-\(UUID().uuidString).mp4"); defer { try? FileManager.default.removeItem(at: tmp) }
        let fit = "scale=\(w):\(h):force_original_aspect_ratio=decrease,pad=\(w):\(h):(ow-iw)/2:(oh-ih)/2,setsar=1,fps=\(s.fps),format=yuv420p"
        var g = "[0:v]setsar=1,fps=\(s.fps),format=yuv420p[a];[1:v]\(fit),fade=t=in:d=0.25[b];"
        g += m.hasAudio ? "[0:a]aresample=48000,aformat=channel_layouts=stereo[c];" : "anullsrc=r=48000:cl=stereo,atrim=duration=\(m.duration)[c];"
        g += sound ? "[1:a]aresample=48000,aformat=channel_layouts=stereo,loudnorm=I=\(s.loudness):TP=-1.5,aresample=48000,apad=whole_dur=\(long),atrim=duration=\(long)[d];" : "anullsrc=r=48000:cl=stereo,atrim=duration=\(long)[d];"
        try await ffmpeg(["-i", clip.path] + (moving ? ["-t", "\(long)"] : ["-loop", "1", "-t", "\(long)"]) + ["-i", outro.path, "-filter_complex", g + "[a][c][b][d]concat=n=2:v=1:a=1[v][s]", "-map", "[v]", "-map", "[s]", "-c:v", "h264_videotoolbox", "-b:v", "\(s.bitrate)", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", tmp.path])
        _ = try FileManager.default.replaceItemAt(clip, withItemAt: tmp)
    }
}

/// A picture, GIF or sound of the person's own at one moment of a clip.
public struct Sticker: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var picture: URL?, sound: URL?
    /// In the recording's time, so it stays with its moment when the clip's edges move.
    public var at: Double, seconds = 2.0
    /// Centre and width as shares of the picture, origin top left.
    public var x = 0.5, y = 0.3, size = 0.4
    public init(picture: URL? = nil, sound: URL? = nil, at: Double) { self.picture = picture; self.sound = sound; self.at = at }

    /// The frames of a GIF with their times, or a single picture.
    public final class Film: @unchecked Sendable {
        public let frames: [(until: Double, image: CGImage)]
        public init?(_ u: URL) {
            guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), CGImageSourceGetCount(s) > 0 else { return nil }
            var t = 0.0, out: [(Double, CGImage)] = []
            for i in 0..<min(240, CGImageSourceGetCount(s)) {
                guard let g = CGImageSourceCreateThumbnailAtIndex(s, i, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 900] as CFDictionary) else { continue }
                let p = CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [CFString: Any], gif = p?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                let d = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1; t += d < 0.02 ? 0.1 : d; out.append((t, g))
            }
            guard !out.isEmpty else { return nil }; frames = out.map { (until: $0.0, image: $0.1) }
        }
        public func at(_ t: Double) -> CGImage { let x = t.truncatingRemainder(dividingBy: max(0.01, frames.last!.until)); return (frames.first { x < $0.until } ?? frames[0]).image }
    }
    /// It pops in and fades out. `t` counts from its first moment.
    func drawn(_ f: Film, _ t: Double, in out: CGRect) -> CIImage? {
        guard t >= 0, t < seconds else { return nil }
        let i = CIImage(cgImage: f.at(t)), into = min(1, t / 0.18), k = out.width * size / i.extent.width * (0.7 + 0.3 * (1 - pow(1 - into, 3))), a = min(1, into * 2, (seconds - t) / 0.2)
        let w = i.extent.width * k, h = i.extent.height * k
        return i.transformed(by: CGAffineTransform(scaleX: k, y: k)).transformed(by: CGAffineTransform(translationX: out.width * x - w / 2, y: out.height * (1 - y) - h / 2))
            .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: a, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: a, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: a, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: a)])
    }
    /// Lays the sounds over a finished file without touching its picture.
    static func sound(_ all: [(URL, Double)], over clip: URL) async throws {
        guard !all.isEmpty else { return }
        let tmp = clip.deletingLastPathComponent().appending(path: "s-\(UUID().uuidString).mp4"), m = try await probe(clip)
        let parts = all.enumerated().map { i, x in "[\(i + 1):a]aresample=48000,aformat=channel_layouts=stereo,atrim=duration=8,loudnorm=I=-18:TP=-3,aresample=48000,adelay=\(Int(x.1 * 1000)):all=1[s\(i)]" }
        let mix = "\(parts.joined(separator: ";"));[0:a]\(all.indices.map { "[s\($0)]" }.joined())amix=inputs=\(all.count + 1):normalize=0:duration=first,alimiter=limit=0.85:level=false[o]"
        try await ffmpeg(["-i", clip.path] + all.flatMap { ["-i", $0.0.path] } + ["-filter_complex", mix, "-map", "0:v:0", "-map", "[o]", "-c:v", "copy", "-t", String(format: "%.4f", m.duration), "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", tmp.path])
        _ = try FileManager.default.replaceItemAt(clip, withItemAt: tmp)
    }
}
