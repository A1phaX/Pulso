import Darwin
import Foundation
import PulsoKit

let usage = """
pulso: find the moment, make it move.

  pulso clip <video or link> [options]
  pulso live <link>        Clip a stream while it is on (--part 10 sets minutes between rounds)
                                  Find highlights and export finished clips
  pulso find <video> [options]    List ranked highlights without exporting
  pulso search <project> [words]  Find a moment you describe in a finished project
  pulso montage <project>         The strongest seconds of every clip in one video
      --each S  --order time|countdown  --name "Title over the opening"
  pulso story <text file>         A Reddit story or thread as pictures for a photo post
      --tale (one long story)  --shape card|tall|portrait  --light  --no-names  --no-counts
      --lines N  --back PICTURE  --out FOLDER
  pulso create [words]            Make a video from words, pictures, footage or a recording
      --from NAME (who said it)  --visual STYLE or all  --pictures A,B  --footage A,B  --voice FILE
      --music MOOD, a file, or off  --length S  --aspect A  --pace P  --grade G  --seed N  --out FILE
  pulso setup                     Install the link downloader (yt-dlp)
  pulso demo <output.mp4>         Make a synthetic podcast to test with
  pulso doctor                    Check that this Mac is ready
  pulso projects                  List projects

Options
  --count N        Most clips (by length)    --length S    Target seconds, 15 to 90 (45)
  --style NAME     Caption style (by kind)   --no-captions
  --font F         A font file you may use, or the name of an installed font
  --aspect A       9:16, 16:9, 1:1, 4:5      --framing M   speaker, face, center, original, blur
  --title NAME     Opening title style (by kind), or off
  --fps N          Frame rate (30)           --bitrate M   Video megabits per second (10)
  --language L     Spoken language (en-US)   --avoid A,B   Categories to skip
  --quality P      Highest download height (1080)
  --tighten        Shorten long stretches without speech
  --pace P         As recorded, Fast, Balanced, Slow or Cinematic
  --like VIDEO     Give the clips the lettering, colour, pace and kind of music of another video
  --trim           Cut short pauses, "um" and words said twice
  --bleep tone|mute  Cover swear words and mask them in captions
  --clean N        Less background noise, 0 to 1       --punch  Move in when people react
  --translate L    Captions in another language, such as es (macOS must have it)
  --editor         Write the cuts for Final Cut Pro, Premiere Pro and DaVinci Resolve instead of videos
  --emoji          Emoji and key words in captions
  --voices         A caption colour for each speaker (downloads a 22 MB voice model the first time)
  --logo FILE --corner "Top right"   --outro FILE (a picture or short video)
  --sticker FILE@S --sound FILE@S    Your own picture, GIF or sound S seconds into the clip (with --only)
  --box X,Y,W,H    Where the player's camera is, 0 to 1   --split N  Its share of the height
  --out DIR        Output folder             --no-ai       Audio and wording signals only
"""

setvbuf(stdout, nil, _IOLBF, 0)
OwnFonts.load()
var args = Array(CommandLine.arguments.dropFirst()), flags: [String: String] = [:], rest: [String] = []
func die(_ m: String) -> Never { FileHandle.standardError.write(Data("pulso: \(m)\n".utf8)); exit(1) }
let switches: Set<String> = ["--no-captions", "--no-ai", "--tighten", "--help", "--no-effects", "--still", "--trim", "--emoji", "--punch", "--voices", "--editor", "--tale", "--light", "--no-names", "--no-counts"], valued: Set<String> = ["--shape", "--font", "--part", "--speed", "--lines", "--back", "--only", "--translate", "--each", "--order", "--name", "--bleep", "--clean", "--logo", "--corner", "--outro", "--sticker", "--sound", "--box", "--split", "--variation", "--size", "--like", "--way", "--json", "--count", "--length", "--style", "--aspect", "--framing", "--fps", "--bitrate", "--language", "--avoid", "--out", "--quality", "--title", "--scenario", "--kind", "--from", "--visual", "--pictures", "--footage", "--voice", "--music", "--pace", "--grade", "--seed"]
while !args.isEmpty {
    let a = args.removeFirst()
    if switches.contains(a) { flags[a] = "1" }
    else if valued.contains(a) { guard !args.isEmpty else { die("\(a) needs a value") }; flags[a] = args.removeFirst() }
    else if a.hasPrefix("--") { die("Unknown option \(a)") } else { rest.append(a) }
}
func number(_ k: String, _ d: Double, _ r: ClosedRange<Double>) -> Double {
    guard let s = flags[k] else { return d }
    guard let v = Double(s), r.contains(v) else { die("\(k) must be between \(Int(r.lowerBound)) and \(Int(r.upperBound))") }
    return v
}
func stamp(_ s: Double) -> String { String(format: "%d:%02d:%02d", Int(s) / 3600, Int(s) / 60 % 60, Int(s) % 60) }

final class Meter: @unchecked Sendable {
    let lock = NSLock(), tty = isatty(1) == 1; var last = "", finished = false, began = Date()
    func show(_ p: PulsoKit.Progress) { lock.withLock {
        let name = p.stage.rawValue
        if name != last { last = name; began = Date(); finished = false }
        if finished { return }
        finished = p.fraction >= 1
        let pct = Int(p.fraction * 100)
        if tty { print("\r\u{1B}[K\(name.padding(toLength: 26, withPad: " ", startingAt: 0)) \(pct)%  \(p.detail.prefix(50))", terminator: p.fraction >= 1 ? "\n" : ""); fflush(stdout) }
        else if p.fraction >= 1 { print("\(name): \(p.resumed ? "already done" : String(format: "%.1f s", Date().timeIntervalSince(began)))") }
    } }
}

func work() async throws {
    switch rest.first {
    case "demo":
        guard rest.count == 2 else { die("Usage: pulso demo <output.mp4>, or pulso demo <folder> --scenario all") }
        if let n = flags["--scenario"] {
            for s in Scenario.allCases where n == "all" || n == s.rawValue { let u = URL(fileURLWithPath: rest[1]).appending(path: s.title + ".mp4"); try await DemoVideo.make(at: u, scenario: s); print(u.path) }
            return
        }
        for p in try await DemoVideo.make(at: URL(fileURLWithPath: rest[1])) { print("\(stamp(p.start)) to \(stamp(p.end))  \(p.name)") }
    case "create":
        var b = Brief(); b.words = rest.dropFirst().joined(separator: " ").replacingOccurrences(of: "\\n", with: "\n"); b.source = flags["--from"] ?? ""
        func files(_ k: String) -> [URL] { (flags[k] ?? "").split(separator: ",").map { URL(fileURLWithPath: String($0)) } }
        b.pictures = files("--pictures"); b.videos = files("--footage"); b.voice = flags["--voice"].map { URL(fileURLWithPath: $0) }
        if flags["--length"] != nil { b.duration = number("--length", 20, 3...180) }
        if let a = flags["--aspect"] { guard let v = AspectRatio(rawValue: a) else { die("Unknown aspect \(a)") }; b.aspect = v }
        if let p = flags["--pace"] { guard let v = Pace(rawValue: p.capitalized) else { die("Pace can be slow, balanced or fast") }; b.pace = v }
        if let g = flags["--grade"] { guard Grade.preset(g) != nil else { die("Unknown grade. Choose from: \(Grade.presets.map(\.name).joined(separator: ", "))") }; b.grade = g }
        if let m = flags["--music"] { if m == "off" { b.music = .none } else if let v = MusicMood(rawValue: m.lowercased()) { b.music = .mood(v) } else if FileManager.default.fileExists(atPath: m) { b.musicFile = URL(fileURLWithPath: m) } else { die("Music can be off, a file, or one of: \(MusicMood.allCases.map(\.rawValue).joined(separator: ", "))") } }
        b.seed = Int(number("--seed", 1, 1...9999)); b.effects = flags["--no-effects"] == nil
        let all = flags["--visual"] == "all"
        if let v = flags["--visual"], !all { guard CreativeStyle.named(v) != nil else { die("Unknown style. Choose from: \(CreativeStyle.all.map(\.name).joined(separator: ", ")), Reverent, or all") }; b.style = v }
        let r = await Director.read(b), out = URL(fileURLWithPath: flags["--out"] ?? "pulso.mp4")
        var chosen: CreativeStyle?
        if let f = flags["--like"] {
            let u = URL(fileURLWithPath: f), d = try await ReferenceDNA.analyse(u, name: u.deletingPathExtension().lastPathComponent)
            guard let way = flags["--way"].map({ w in ReferenceDNA.Direction.allCases.first { "\($0)" == w } }) ?? .closely else { die("--way can be \(ReferenceDNA.Direction.allCases.map { "\($0)" }.joined(separator: ", "))") }
            chosen = d.style(way); print("Reference: " + d.report.map { "\($0.0): \($0.1)" }.joined(separator: ". "))
        }
        print("Style: \(all ? "all" : r.style). \(r.why)\(r.category.isEmpty ? "" : " Kind: \(r.category).")")
        for s in all ? CreativeStyle.all + [.reverent] : [chosen ?? CreativeStyle.named(r.style)!] {
            let c = try await Director.compose(b, reading: r, style: s), u = all ? out.deletingPathExtension().appendingPathExtension("\(s.name.lowercased()).mp4") : out, t = Date()
            for n in c.notes { print("Note: \(n)") }
            if flags["--still"] != nil {
                let k = try await Composer(c), times = c.texts.isEmpty ? [c.duration * 0.5] : [c.texts[0], c.texts[c.texts.count / 2], c.texts.last!].map { $0.start + ($0.end - $0.start) * 0.72 }
                for (i, x) in times.enumerated() { let j = u.deletingPathExtension().appendingPathExtension("\(i).png"); try Composer.save(try k.still(at: x), to: j) }
            } else { try await Composer.render(c, to: u) }
            print("\(s.name): \(u.path)  \(String(format: "%.1f", c.duration)) s, \(c.shots.count) shots, \(c.texts.count) texts, made in \(String(format: "%.1f", Date().timeIntervalSince(t))) s")
        }
    case "setup":
        let r = try await Setup.latestYtDlp()
        print("yt-dlp \(r.version), \(r.size / 1_000_000) MB, from github.com/yt-dlp/yt-dlp\nInstalling to \(Paths.tools.path)")
        try await Setup.install(r); print("Done. The download matched its published checksum.")
    case "projects":
        for p in try Store().projects() { print("\(p.title)  \(stamp(p.info.duration))  \(p.source.path)") }
    case "faces": // for checking the player-camera detector on real footage: pulso faces <file> <start> <seconds>
        guard rest.count == 4, let from = Double(rest[2]), let long = Double(rest[3]) else { die("Usage: pulso faces <file> <start> <seconds>") }
        print(try await ClipRenderer.faceReport(URL(fileURLWithPath: rest[1]), from: from, seconds: long))
    case "screen": // for checking what a game keeps on screen, on real footage: pulso screen <file> <start> <seconds>
        guard rest.count >= 4, let from = Double(rest[2]), let long = Double(rest[3]) else { die("Usage: pulso screen <file> <start> <seconds> [picture.png]") }
        print(try await Protected.report(URL(fileURLWithPath: rest[1]), from: from, seconds: long, picture: rest.count > 4 ? URL(fileURLWithPath: rest[4]) : nil))
    case "passages": // for checking which parts of a conversation stand alone: pulso passages <project> [turns.json]
        guard rest.count >= 2 else { die("Usage: pulso passages <project> [turns.json]") }
        print(try await Checks.passages(rest[1], turns: rest.count > 2 ? URL(fileURLWithPath: rest[2]) : nil))
    case "reference": // measures the style of a video: pulso reference <file> [--json FILE]
        guard rest.count == 2 else { die("Usage: pulso reference <video file>") }
        let u = URL(fileURLWithPath: rest[1]), t = Date(), d = try await ReferenceDNA.analyse(u, name: u.deletingPathExtension().lastPathComponent)
        print("REFERENCE DNA"); for (k, v) in d.report { print("  \(k): \(v)") }
        print("  Nearest PULSO style: \(d.nearestName)\n  Measured in \(String(format: "%.1f", Date().timeIntervalSince(t))) s")
        if let j = flags["--json"] { try Data(try Pipeline.json(d).utf8).write(to: URL(fileURLWithPath: j)) }
    case "doctor":
        var ok = true
        for c in await Doctor.run() { print("\(c.passed ? "✓" : c.required ? "✗" : "○") \(c.name): \(c.detail)"); if !c.passed && c.required { ok = false } }
        if !ok { exit(1) }
    case "story":
        guard rest.count > 1 else { die("Which text? pulso story story.txt") }
        let f = URL(filePath: rest[1]), s = PostStory.read(try String(contentsOf: f, encoding: .utf8), (flags["--tale"] != nil) ? .tale : .answers)
        var look = StoryLook(); look.shape = switch flags["--shape"] { case "tall": .tall; case "portrait": .portrait; default: .card }
        look.light = (flags["--light"] != nil); look.names = flags["--no-names"] == nil; look.counts = flags["--no-counts"] == nil; look.lines = flags["--lines"].flatMap(Int.init) ?? look.lines; look.background = flags["--back"].map { URL(filePath: $0) }
        let made = try StoryCards.write(s, look, to: flags["--out"].map { URL(filePath: $0) } ?? f.deletingPathExtension())
        print("\(made.count) pictures in \(made[0].deletingLastPathComponent().path)"); if made.count > StoryCards.most { print("TikTok takes \(StoryCards.most) in one post, so this needs two.") }; return
    case "post": // the words to post saved clips with: pulso post <project id or start of it>
        guard rest.count == 2 else { die("Usage: pulso post <project>") }
        let store = try Store(), pipe = Pipeline(store: store); guard let a = try store.projects().first(where: { $0.id.hasPrefix(rest[1]) }).flatMap({ try pipe.saved($0) }) else { die("No finished project starts with \(rest[1]). See: pulso projects") }
        for c in a.outcome.candidates {
            let p = try await pipe.postIdeas(a, c, title: c.title)
            print("\n\(c.title)\n  Caption: \(p.caption)\n  Others: \(p.others.joined(separator: " | "))\n  Description: \(p.description)\n  \(p.hashtags.joined(separator: " "))")
        }
        return
    case "find", "clip", "export", "search", "montage", "live": // export uses the clips already chosen: pulso export <project id or start of it>
        guard rest.count == 2 || rest[0] == "search" else { die("Usage: pulso \(rest[0]) <video>") }
        var pref = HighlightPreferences(), set = ExportSettings()
        pref.count = Int(number("--count", 10, 1...50)); pref.automatic = flags["--count"] == nil; pref.target = number("--length", 45, 15...90); pref.useLanguageModel = flags["--no-ai"] == nil
        if let f = flags["--kind"] { guard let v = ContentFocus(rawValue: f) else { die("Kind can be automatic, gaming, streamer, conversation or recitation") }; pref.focus = v }
        for a in (flags["--avoid"] ?? "").split(separator: ",") { guard let c = PulsoKit.Category(rawValue: a.lowercased()) else { die("Unknown category \(a)") }; pref.avoid.insert(c) }
        set.fps = Int(number("--fps", 30, 15...60)); set.bitrate = Int(number("--bitrate", 10, 1...80) * 1e6); set.captions = flags["--no-captions"] == nil; set.tighten = flags["--tighten"] != nil
        if let a = flags["--aspect"] { guard let v = AspectRatio(rawValue: a) else { die("Unknown aspect \(a)") }; set.aspect = v }
        if let z = flags["--size"] { let p = z.lowercased().split(separator: "x").compactMap { Int($0) }; guard p.count == 2 else { die("--size looks like 1080x1920") }; (set.customWidth, set.customHeight) = (p[0], p[1]) }
        if let g = flags["--grade"] { guard let v = Grade.preset(g) else { die("Unknown colour. Choose from: \(Grade.presets.map(\.name).joined(separator: ", "))") }; set.grade = v }
        if let m = flags["--music"], m.lowercased() != "off" { if let v = MusicMood(rawValue: m.lowercased()) { set.music = v } else if FileManager.default.fileExists(atPath: m) { set.musicFile = URL(fileURLWithPath: m) } else { die("Unknown music. Choose from: \(MusicMood.allCases.map(\.rawValue).joined(separator: ", ")), or give a file") } }
        set.extras.trims = flags["--trim"] != nil; set.extras.emoji = flags["--emoji"] != nil; set.extras.punch = flags["--punch"] != nil; set.extras.voices = flags["--voices"] != nil; set.extras.clean = number("--clean", 0, 0...1); set.extras.share = number("--split", 0.36, 0.2...0.6)
        if let b = flags["--bleep"] { guard let v = Extras.Bleep(rawValue: b) else { die("--bleep is tone or mute") }; set.extras.bleep = v }
        func own(_ k: String) -> URL? { flags[k].map { p in guard FileManager.default.fileExists(atPath: p) else { die("\(p) is not there") }; return URL(fileURLWithPath: p) } }
        set.extras.logo = own("--logo"); set.extras.outro = own("--outro"); if let c = flags["--corner"] { guard let v = Extras.Corner.allCases.first(where: { $0.rawValue.lowercased() == c.lowercased() }) else { die("--corner is one of: \(Extras.Corner.allCases.map(\.rawValue).joined(separator: ", "))") }; set.extras.corner = v }
        if let b = flags["--box"] { let v = b.split(separator: ",").compactMap { Double($0) }; guard v.count == 4 else { die("--box looks like 0.7,0.6,0.3,0.4") }; set.extras.box = CGRect(x: v[0], y: v[1], width: v[2], height: v[3]) }
        if let f = flags["--framing"] { guard let v = FramingMode(rawValue: f) else { die("Unknown framing \(f)") }; set.framing = v }
        if let s = flags["--style"] { guard let v = CaptionStyle.preset(s) else { die("Unknown style. Choose from: \(CaptionStyle.presets.map(\.name).joined(separator: ", "))") }; set.style = v }
        if let t = flags["--title"] { if t.lowercased() == "off" { set.titles = false } else { guard let v = TitleStyle.preset(t) else { die("Unknown title style. Choose from: \(TitleStyle.presets.map(\.name).joined(separator: ", ")), or off") }; set.title = v } }
        set.extras.translate = flags["--translate"]
        if let p = flags["--pace"] { guard let v = EditingSpeed.allCases.first(where: { $0.rawValue.lowercased() == p.lowercased() }) else { die("--pace is one of: \(EditingSpeed.allCases.map(\.rawValue).joined(separator: ", "))") }; v.apply(to: &set) }
        if let l = own("--like") { let d = try await ReferenceDNA.analyse(l, name: l.deletingPathExtension().lastPathComponent); d.dress(&set); print("Style taken from \(d.name): \(set.style.font), \(set.music?.rawValue ?? "no") music, a new view every \(set.beat.map { String(format: "%.1f", $0) } ?? "–") seconds") }
        let meter = Meter(), store = try Store()
        var pipe = Pipeline(store: store, onProgress: { meter.show($0) })
        var src = URL(fileURLWithPath: rest[1]), title: String?, credit = "", origin: RemoteVideo?, language = flags["--language"] ?? "en-US"
        let before = ["export", "search", "montage"].contains(rest[0]) ? try store.projects().first { $0.id.hasPrefix(rest[1]) }.flatMap { try pipe.saved($0) } : nil
        if ["export", "search", "montage"].contains(rest[0]), before == nil { die("No finished project starts with \(rest[1]). See: pulso projects") }
        if rest[0] == "live" {
            let isFile = FileManager.default.fileExists(atPath: rest[1]), v = isFile ? nil : try await RemoteSource.look(rest[1], live: true)
            if let v, v.live != true { die("That stream is not live now. Use: pulso clip \(rest[1])") }
            let name = v?.title ?? src.deletingPathExtension().lastPathComponent, home = store.home.appending(path: "downloads")
            // A file is played as if it were being streamed, to check live clipping without a stream.
            let rec = if let v { try RemoteSource.tape(v, to: home) } else { try await Live.Tape.replay(src, speed: number("--speed", 1, 1...20), to: home) }
            var live = Live(); live.part = number("--part", 10, 3...60) * 60
            let folder = flags["--out"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies/PULSO/\(Pipeline.safeName(name))")
            print("Recording \(name). Press Control-C once to stop recording and finish the clips, twice to quit."); stopLive = { rec.stop() }
            let seen = LiveSeen()
            let end = try await live.run(rec, title: name, origin: v, store: store, preferences: pref, settings: set, locale: language, to: folder) { seen.show($0) }
            if end.recorded < 1 { throw RemoteSource.whyEmpty(rec, rest[1]) }
            if let t = end.trouble { print("Note: \(t)") }
            print("\nThe stream has ended. \(stamp(end.recorded)) recorded, \(end.clips.count) clips in \(folder.path)"); return
        }
        if rest[1].lowercased().hasPrefix("http"), !RemoteSource.isLink(rest[1]) { die("That link is not complete. Paste the full address, such as https://youtu.be/…") }
        if RemoteSource.isLink(rest[1]) {
            let v = try await RemoteSource.look(rest[1]); title = v.title; credit = v.credit; origin = v
            if flags["--language"] == nil, !Recitation.applies(v.title, pref.focus) { language = try await AppleTranscriber.locale(for: v.language, chosen: language) }
            print("\(v.title)\n\(v.uploader), \(stamp(v.duration))")
            src = try await RemoteSource.download(v, maxHeight: Int(number("--quality", 1080, 144...4320)), to: store.home.appending(path: "downloads")) { meter.show(PulsoKit.Progress(stage: .importing, fraction: $0, detail: v.title)) }
        }
        let began = Date(); pipe.onClips = { a in log("clip \(a.outcome.candidates.count) finished after \(Int(Date().timeIntervalSince(began))) s") }
        let a = if let before { before } else { try await pipe.analyze(src, locale: language, preferences: pref, title: title, origin: origin) }
        print("")
        if before == nil { for n in a.outcome.notes { print("Note: \(n)") }
        for (i, c) in a.outcome.candidates.enumerated() {
print("""
                \(i + 1). [\(Int(c.scores.overall.rounded()))] \(c.title)
                   \(stamp(c.start)) to \(stamp(c.end)), \(Int(c.duration.rounded())) s, \(c.story?.kind.label ?? "not studied") (\(c.category.rawValue)), engagement potential: \(c.scores.potentialLabel)
                   Why: \(c.explanation)
                   What happens: \(c.metadata.description)
                   Cause: \(c.story?.cause ?? "")
                   Signs: \((c.reasons + c.concerns.map { "⚠ \($0)" }).joined(separator: "; "))
                   Other titles: \(c.metadata.titles.dropFirst().joined(separator: " | "))
                   \(c.scores.weighting.map { "\($0.0) \(Int(c.scores[keyPath: $0.1]))" }.joined(separator: ", "))
                """)
        }
        }
        if !credit.isEmpty { print("\nCredit when you post: \(credit)") }
        let own = set; set.suit(a.outcome.focus, a.outcome.genre?.kind); if flags["--style"] != nil { set.style = own.style }; if flags["--title"] != nil { set.title = own.title }
        if let v = flags["--variation"] { guard let x = Variation.named(v) else { die("Unknown edit. Choose from: \(Variation.all.map(\.name).joined(separator: ", "))") }; set = x.settings(set, for: a.outcome.focus) }
        var chosen = flags["--only"].flatMap(Int.init).map { n in a.outcome.candidates.enumerated().filter { $0.offset == n - 1 }.map(\.element) } ?? a.outcome.candidates
        if let f = flags["--font"] { let name = FileManager.default.fileExists(atPath: f) ? try OwnFonts.add(URL(fileURLWithPath: f)).first! : f; set.style.font = name; set.title.font = name }
        guard rest[0] != "find" else { return }
        if set.extras.voices, !Voices.isReady { print("Getting the voice model (\(Voices.size)), once"); try await Voices.fetch() }
        for (k, isSound) in [("--sticker", false), ("--sound", true)] { if let v = flags[k] {
            let p = v.split(separator: "@"); guard p.count == 2, let at = Double(p[1]), FileManager.default.fileExists(atPath: String(p[0])), chosen.count == 1 else { die("\(k) looks like file.gif@3.5 and needs --only") }
            let u = URL(fileURLWithPath: String(p[0])); chosen[0].stickers = (chosen[0].stickers ?? []) + [isSound ? Sticker(sound: u, at: chosen[0].start + at) : Sticker(picture: u, at: chosen[0].start + at)]
        } }
        if rest[0] == "search" {
            guard rest.count > 2 else { die("Say what to look for: pulso search <project> \"the part where…\"") }
            let found = try await pipe.search(a, for: rest.dropFirst(2).joined(separator: " ")); print("")
            if found.isEmpty { print("Nothing like that is said or shown in this video.") }
            for c in found { print("\(stamp(c.start)) to \(stamp(c.end))  \(c.title)\n   \(c.metadata.description)") }
            return
        }
        let out = flags["--out"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies/PULSO/\(Pipeline.safeName(a.project.title))")
        print("")
        if rest[0] == "montage" {
            var m = Montage(); m.each = number("--each", 9, 3...30); m.title = flags["--name"] ?? ""; if flags["--order"] == "countdown" { m.order = .countdown }
            print(try await pipe.montage(a, clips: chosen, m, settings: set, to: out).path); return
        }
        if flags["--editor"] != nil {
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            for k in EditorFile.Kind.allCases { let u = out.appending(path: "\(Pipeline.safeName(a.project.title)).\(k.ending)"); try EditorFile.make(chosen.map { (a.job($0, set), $0) }, project: a.project.title, k).write(to: u, atomically: true, encoding: .utf8); print("\(k.rawValue): \(u.path)") }
            return
        }
        for e in try await pipe.export(a, clips: chosen, settings: set, to: out) {
            print("\(e.quality.passed ? "✓" : "✗") \(e.video.path)  [\(e.framing)]")
            for q in e.quality.checks { print("    \(q.passed ? "✓" : "✗") \(q.name): \(q.detail)") }
        }
    default: print(usage); if flags["--help"] == nil && !rest.isEmpty { exit(1) }
    }
}

/// The first Control-C during a stream ends the recording and keeps the clips.
nonisolated(unsafe) var stopLive: (() -> Void)?
/// Prints what changed while a stream is being clipped.
final class LiveSeen: @unchecked Sendable {
    private let lock = NSLock(); private var step = "", clips = 0
    func show(_ s: Live.State) { lock.withLock {
        let now = s.working.map { "\(stamp($0.lowerBound)) to \(stamp($0.upperBound)): \(s.step)" } ?? ""
        if now != step { step = now; if !now.isEmpty { print("[\(stamp(s.recorded)) recorded] \(now)") } }
        for c in s.clips.dropFirst(clips) { print("\(c.quality.passed ? "✓" : "✗") \(c.video.path)") }; clips = s.clips.count
    } }
}
let task = Task { do { try await work(); exit(0) } catch is CancellationError { print("\nStopped. Run the same command to continue from the last finished step."); exit(130) } catch { die(error.localizedDescription) } }
signal(SIGINT, SIG_IGN)
let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
interrupt.setEventHandler { if let s = stopLive { print("\nRecording stopped. Finishing the clips."); stopLive = nil; s() } else { task.cancel() } }
interrupt.resume()
dispatchMain()
