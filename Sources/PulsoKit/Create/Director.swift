import Foundation

/// Turns a brief into a composition: reads the message, chooses a style, sets the words in time and picks pictures and sound.
public enum Director {
    /// What the message is and how it should feel.
    public struct Reading: Codable, Hashable, Sendable {
        public var category = "", style = "Cinematic", why = "", sacred = false
        public init() {}
    }

    // MARK: Understanding

    static let sacredWords: Set<String> = ["allah", "quran", "qur'an", "surah", "ayah", "hadith", "prophet", "islam", "islamic", "muslim", "bible", "psalm", "psalms", "proverbs", "gospel", "jesus", "christ", "scripture", "torah", "talmud", "gita", "buddha", "dharma", "prayer", "god", "lord", "ﷺ"]
    private static let cues: [(String, [String])] = [
        ("Energetic", ["workout", "gym", "fitness", "sale", "hurry", "hustle", "sport", "sports", "win", "faster", "party", "launch", "game", "gaming"]),
        ("Professional", ["business", "company", "customers", "finance", "invest", "product", "strategy", "team", "marketing", "clients", "service"]),
        ("Modern", ["technology", "tech", "ai", "app", "software", "design", "future", "tip", "tips", "how", "tutorial", "learn"]),
        ("Dramatic", ["war", "death", "betrayal", "danger", "enemy", "fight", "crime", "secret", "dark"]),
        ("Emotional", ["love", "mother", "father", "family", "miss", "heart", "goodbye", "loss", "grief", "forgive", "child", "tears"]),
        ("Natural", ["nature", "forest", "mountain", "ocean", "garden", "travel", "sun", "earth", "river"]),
        ("Vintage", ["history", "nostalgia", "yesterday", "remember", "letter", "old", "childhood", "century"]),
        ("Documentary", ["scientists", "study", "research", "discovered", "report", "news", "percent", "species"]),
        ("Dark", ["night", "alone", "silence", "lonely", "stars", "fear"]),
        ("Aesthetic", ["beauty", "soft", "dream", "flowers", "poem", "gentle", "fashion"]),
        ("Cinematic", ["believe", "dreams", "success", "discipline", "courage", "strength", "journey", "never", "greatness"]),
    ]

    /// A reading from the words alone. Also what is used when the on-device model is unavailable.
    static func guess(_ b: Brief) -> Reading {
        let w = Timeline.words([b.words, b.source, b.idea, b.category].joined(separator: " ")), set = Set(w); var r = Reading()
        r.sacred = !set.isDisjoint(with: sacredWords)
        if r.sacred { r.category = b.category.isEmpty ? "religious" : b.category; r.style = "Reverent"; r.why = "The words are sacred or devotional, so the setting stays calm."; return r }
        let best = cues.map { ($0.0, w.filter(Set($0.1).contains).count) }.max { $0.1 < $1.1 }
        if let best, best.1 > 0 { r.style = best.0; r.why = "The wording suits it." } else { r.why = "It suits most messages." }
        r.category = b.category; return r
    }
    public static func read(_ b: Brief, model: (any LanguageModel)? = AppleLanguageModel()) async -> Reading {
        var r = guess(b)
        // A named style, or devotional words, is not up for discussion.
        if r.sacred || b.style.flatMap(CreativeStyle.named) != nil { if let s = b.style.flatMap(CreativeStyle.named) { r.style = s.name; r.why = "You chose it." }; return r }
        guard let m = model, m.unavailableReason == nil, !b.isEmpty else { return r }
        do { if let q = try await m.creativeReading(b), CreativeStyle.named(q.style) != nil { r.style = q.style; r.why = q.why; if r.category.isEmpty { r.category = q.category } } }
        catch { log("director: went on without the model: \(error)") }
        return r
    }

    // MARK: Words in time

    /// Splits a text where a reader would pause. The words themselves are never changed.
    static func phrases(_ text: String, most: Int) -> [String] {
        var out: [String] = []
        for para in text.components(separatedBy: .newlines) {
            let words = para.split(separator: " ").map(String.init); guard !words.isEmpty else { continue }
            var clauses: [[String]] = [], now: [String] = []
            for w in words { now.append(w); if let c = w.last(where: { !"\"\u{201D}\u{2019}')".contains($0) }), ".!?;:,\u{2014}\u{061B}\u{061F}\u{060C}".contains(c) { clauses.append(now); now = [] } }
            if !now.isEmpty { clauses.append(now) }
            var line: [String] = []
            func close() { if !line.isEmpty { out.append(line.joined(separator: " ")); line = [] } }
            for c in clauses {
                let ended = line.last.map { ".!?".contains($0.last ?? " ") } ?? false
                if line.count + c.count > most || (ended && line.count >= max(2, most / 2)) { close() }
                if c.count <= most { line += c; continue }
                // A long clause breaks into even parts, before a joining word if one is near.
                let joins: Set<String> = ["and", "but", "or", "that", "which", "who", "when", "because", "to", "for", "with", "from", "in", "of", "if", "than", "so", "until", "while", "between", "what", "where", "how", "as", "by", "is", "are"]
                // Words that promise more. A line that ends on one leaves the reader hanging.
                let open = joins.union(["the", "a", "an", "my", "your", "his", "her", "our", "their", "its", "not", "you", "i", "we", "they", "he", "she", "it", "this", "very", "was", "were", "be", "at", "on"])
                var rest = c[...]
                while rest.count > most {
                    let parts = Int((Double(rest.count) / Double(most)).rounded(.up)), aim: Int = Int((Double(rest.count) / Double(parts)).rounded(.up)), from = rest.startIndex
                    let at = (max(2, aim - 3)...min(most, max(aim, aim + 2))).filter { $0 < rest.count - 1 }.min { a, b in
                        func cost(_ k: Int) -> Double { abs(Double(k - aim)) - (["and", "but", "or", "because"].contains(rest[from + k].lowercased()) ? 2.6 : joins.contains(rest[from + k].lowercased()) ? 1.2 : 0) + (open.contains(rest[from + k - 1].lowercased()) ? 1.8 : 0) + (rest.count - k == 1 ? 2 : 0) }
                        return cost(a) < cost(b) } ?? aim
                    out.append(rest.prefix(at).joined(separator: " ")); rest = rest.dropFirst(at)
                }
                line = Array(rest)
            }
            close()
        }
        return out
    }

    /// Reading time for a phrase, never too short to read twice at a glance.
    static func time(_ phrase: String, _ s: CreativeStyle, _ pace: Double) -> Double { max(s.words <= 3 ? 0.75 : 1.9, Double(phrase.split(separator: " ").count) * s.reading + s.look.enter * 0.6 + s.look.leave + (s.words <= 3 ? 0.1 : 0.8)) * (0.6 + 0.4 * pace) }

    // MARK: Composing

    public static func compose(_ b: Brief, reading r: Reading, style chosen: CreativeStyle? = nil) async throws -> Composition {
        guard !b.isEmpty else { throw PulsoError("Add words, a picture, a video or a recording first.") }
        let s = chosen ?? CreativeStyle.named(b.style ?? r.style) ?? CreativeStyle.all[0]
        var c = Composition(), dice = Dice(b.seed &* 31 &+ s.name.count)
        c.width = b.aspect.size.width; c.height = b.aspect.size.height; c.style = s.name
        c.grade = b.grade.flatMap(Grade.preset) ?? s.grade
        let mood: MusicMood? = switch b.music { case .none: nil; case .mood(let m): m; case .automatic: r.sacred || b.musicFile != nil ? nil : s.mood }
        c.sound.music = b.musicFile == nil ? mood : nil; c.sound.musicFile = b.musicFile; c.sound.musicSeed = b.seed; c.sound.voice = b.voice
        if r.sacred, case .automatic = b.music { c.notes.append("No music was added, because these are devotional words. You can turn it on.") }
        let beat = mood.map { 60 / $0.tempo } ?? 0, pace = b.pace.factor
        func onBeat(_ t: Double) -> Double { beat > 0 ? (t / beat).rounded() * beat : t }

        // Words
        var phrases = phrases(b.words, most: s.words), t = b.words.isEmpty ? 0 : 0.35
        var spans: [(String, Double)] = phrases.map { ($0, time($0, s, pace)) }
        let tail = b.source.isEmpty ? 0.9 : 2.4
        var voiceLong: Double?
        if let v = b.voice { voiceLong = try await probe(v).audioDuration }
        let natural = spans.reduce(0) { $0 + $1.1 } + tail + t, wanted = voiceLong ?? b.duration
        if let w = wanted, !spans.isEmpty {
            // Stretch or tighten to the wanted length, but never below what can be read.
            let k = max(0.72, min(2.2, (w - tail - t) / max(0.1, natural - tail - t))); spans = spans.map { ($0.0, $0.1 * k) }
            if k <= 0.721 { c.notes.append("The words need more time than \(Int(w)) seconds, so the video is longer.") }
        }
        let palette = s.palettes[Int(dice.next() % UInt64(s.palettes.count))]
        var look = s.look; let media = !b.pictures.isEmpty || !b.videos.isEmpty
        if !media, [.plain, .shapes].contains(s.scenes[0]) { look.color = Self.readable(on: palette, look) }
        if media, look.shadow < 16, look.backing == .none { look.color = RGBA(0xFFFFFF); look.shadow = 26 }
        if b.aspect == .landscape { look.measure = min(look.measure, 0.66) }
        var starts: [Double] = []
        for (i, p) in spans.enumerated() {
            let from = i == 0 ? t : onBeat(t), to = max(from + 0.5, i + 1 < spans.count ? onBeat(from + p.1) : from + p.1 + (b.source.isEmpty ? 0 : 0.6))
            starts.append(from); c.texts.append(TextCue(p.0, from, to, look: look)); t = to
        }
        phrases = []
        if !b.source.isEmpty, let last = c.texts.last {
            // The source stays with the closing words, smaller and below them.
            var small = look; small.size = look.size * 0.46; small.uppercase = false; small.italic = false; small.position = min(0.86, look.position + 0.22); small.animation = .fade; small.enter = 0.8; small.backing = .none; small.tracking = 1
            let from = min(last.start + 0.8, last.end - 0.5), end = last.end + 1.6
            c.texts[c.texts.count - 1].end = end; c.texts.append(TextCue(b.source, from, end, look: small)); t = end
        }
        var total = max(t + (b.words.isEmpty ? 0 : 0.5), voiceLong ?? 0)
        if b.words.isEmpty { total = wanted ?? max(6, Double(b.pictures.count + b.videos.count) * min(4, s.shot) * pace) }
        else if let w = wanted, w > total { total = w }

        // Pictures. A change falls where a new phrase begins, on the beat, once the shot has had its time.
        var shotLong = s.shot * pace
        if media { shotLong = min(shotLong, max(1.2, total / Double(b.pictures.count + b.videos.count))) }
        var cuts = [0.0]
        if !b.words.isEmpty, !media || starts.count >= b.pictures.count + b.videos.count {
            for x in starts.dropFirst() where x - cuts.last! >= shotLong * 0.8 && total - x > min(1.4, shotLong * 0.6) { cuts.append(x) }
        } else { var x = shotLong; while x < total - shotLong * 0.4 { cuts.append(onBeat(x) > cuts.last! + 0.4 ? onBeat(x) : x); x = cuts.last! + shotLong } }
        // Footage longer than its share is entered further in, so repeated use shows something new.
        var lengths: [URL: Double] = [:]; for v in b.videos { lengths[v] = try await probe(v).duration }
        let own: [Picture] = b.videos.map { .video($0, from: 0) } + b.pictures.map { .image($0) }
        var used: [URL: Double] = [:]
        for (i, a) in cuts.enumerated() {
            let e = i + 1 < cuts.count ? cuts[i + 1] : total, over = i == 0 ? 0 : min(s.transitionTime, (e - a) * 0.4)
            var pic: Picture
            if own.isEmpty { pic = .drawn(Backdrop(s.scenes[(i + b.seed - 1) % s.scenes.count], palette, seed: b.seed * 100 + i)) }
            else {
                pic = own[i % own.count]
                if case .video(let u, _) = pic { let long = lengths[u] ?? 0, from = min(used[u] ?? 0, max(0, long - (e - a) - 1.2)); used[u] = from + (e - a); pic = .video(u, from: from) }
            }
            if case .drawn(let d) = pic, let last = c.shots.last, case .drawn(let q) = last.picture, q.scene == d.scene, [.plain, .paper, .pattern].contains(d.scene) { c.shots[c.shots.count - 1].end = e; continue }
            c.shots.append(Shot(pic, a, e, motion: s.motions[i % s.motions.count], amount: s.movement, transition: i == 0 ? .cut : s.transition, transitionTime: over))
        }
        // Effects mark real changes only, never closer than a few seconds, and never under devotional words.
        if b.effects, s.effects > 0, !r.sacred {
            var last = -9.0
            for shot in c.shots.dropFirst() where shot.start - last >= 3 / max(0.2, s.effects) * 0.8 && shot.start < total - 1 {
                let kind: SoundCue.Kind = s.name == "Dramatic" ? .impact : .whoosh, lead = kind == .whoosh ? 0.28 : 0
                c.sound.effects.append(SoundCue(kind, at: max(0, shot.start - lead), level: 0.12 + 0.2 * s.effects)); last = shot.start
            }
        }
        // Words over someone's own footage are easier to read when the picture is a little darker.
        if media, !b.words.isEmpty { c.grade.brightness -= 0.06 }
        return c
    }

    static func light(_ c: RGBA) -> Double { func l(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }; return 0.2126 * l(c.r) + 0.7152 * l(c.g) + 0.0722 * l(c.b) }
    static func contrast(_ a: RGBA, _ b: RGBA) -> Double { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
    /// On flat colour the letters are dark or light, whichever reads better.
    static func readable(on p: Palette, _ l: TextLook) -> RGBA { let dark = RGBA(0x141414), pale = RGBA(0xFAFAF7), ground = p.top.mixed(p.bottom, 0.5); return contrast(dark, ground) >= contrast(pale, ground) ? dark : pale }
}
