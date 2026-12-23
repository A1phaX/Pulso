import CryptoKit
import Foundation

public struct RemoteVideo: Codable, Sendable {
    public var link: String, id: String, site: String, title: String, uploader: String
    public var duration: Double
    public var thumbnail: URL?
    public var license: String? = nil, language: String? = nil
    public var chapters: [Chapter]? = nil
    /// The stream is on right now.
    public var live: Bool? = nil
    /// YouTube's "most replayed" graph, and whether the live chat can be read back. Both only when the site gives them.
    public var heat: [Audience.Heat]? = nil, hasChat: Bool? = nil
    public var isCreativeCommons: Bool { license?.lowercased().contains("creative commons") ?? false }
    /// Creative Commons asks for the creator to be named. Naming them is good manners everywhere else.
    public var credit: String { isCreativeCommons ? "Video: \u{201C}\(title)\u{201D} by \(uploader), \(link), CC BY, edited" : "Clip from \(uploader): \(link)" }
}

/// Links through yt-dlp. Private, paid and DRM-protected videos are refused, not worked around.
public enum RemoteSource {
    public static func isLink(_ s: String) -> Bool { URL(string: s).map { ["http", "https"].contains($0.scheme?.lowercased()) && $0.host() != nil } ?? false }

    static var common: [String] {
        // The person's own yt-dlp settings could add cookies or change output names.
        var a = ["--ignore-config", "--no-playlist", "--no-warnings", "--sleep-requests", "1"]
        if let n = Tool.node.path { a += ["--js-runtimes", "node:\(n)"] } else if let d = Tool.deno.path { a += ["--js-runtimes", "deno:\(d)"] }
        if let f = Tool.ffmpeg.path { a += ["--ffmpeg-location", f] }
        return a
    }

    /// `live` accepts a stream that is still on. Everywhere else it is refused, because its end is not there yet.
    public static func look(_ link: String, live: Bool = false) async throws -> RemoteVideo {
        guard isLink(link) else { throw PulsoError("That is not a video link.") }
        struct Info: Decodable { let id: String, extractor_key: String?, title: String?, uploader: String?, duration: Double?, thumbnail: String?, live_status: String?, _type: String?, license: String?, language: String?, chapters: [Part]?, heatmap: [Spot]?, subtitles: [String: Skip]? }
        struct Spot: Decodable { let start_time: Double, end_time: Double, value: Double }
        struct Skip: Decodable { init(from: Decoder) {} }
        struct Part: Decodable { let title: String?, start_time: Double?, end_time: Double? }
        // A link looked at this week is not asked for again. The most-replayed graph hardly changes in that time.
        let note = Paths.home.appending(path: "links/\(key(link)).json")
        if let at = try? FileManager.default.attributesOfItem(atPath: note.path)[.modificationDate] as? Date, Date().timeIntervalSince(at) < 7 * 86400, let v = try? JSONDecoder().decode(RemoteVideo.self, from: Data(contentsOf: note)) { return v }
        try mayAsk(link)
        let r: RunResult
        do { r = try await steady([3, 8, 20]) { try await run(.ytdlp, common + ["-J", "--", link]) } } catch let e as PulsoError { throw explain(e, link) }
        let i = try JSONDecoder().decode(Info.self, from: r.out)
        if i._type == "playlist" { throw PulsoError("That link is a playlist or channel. Use the link of a single video.") }
        if i.live_status == "is_live", !live { throw PulsoError("This stream is still live. Paste it on the first screen and press Find clips to clip it while it runs, or import it once the replay is available.") }
        if i.live_status == "is_upcoming" { throw PulsoError("This stream has not started yet.") }
        var v = RemoteVideo(link: link, id: i.id, site: i.extractor_key ?? "video", title: i.title ?? i.id, uploader: i.uploader ?? "", duration: i.duration ?? 0, thumbnail: i.thumbnail.flatMap(URL.init(string:)))
        v.heat = i.heatmap?.map { Audience.Heat(start: $0.start_time, end: $0.end_time, value: $0.value) }; v.hasChat = i.subtitles?["live_chat"] != nil
        v.license = i.license; v.language = i.language
        if i.live_status == "is_live" { v.live = true; return v } // not kept, because this changes when the stream ends
        v.chapters = i.chapters?.compactMap { p in p.start_time.map { Chapter(title: p.title ?? "", start: $0, end: p.end_time ?? $0) } }
        try? FileManager.default.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true); try? JSONEncoder().encode(v).write(to: note, options: .atomic)
        return v
    }

    /// Interrupted downloads continue from where they stopped.
    public static func download(_ v: RemoteVideo, maxHeight: Int, to folder: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "\(v.site)-\(v.id)-\(maxHeight)".map { $0.isLetter || $0.isNumber || "-_".contains($0) ? String($0) : "_" }.joined(), out = folder.appending(path: name + ".mp4")
        if FileManager.default.fileExists(atPath: out.path) { progress?(1); return out }
        let free = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
        if Double(free) < v.duration * 1_200_000 + 5e9 { throw PulsoError("Not enough free storage to download this video.") }
        try mayAsk(v.link)
        let h = maxHeight, seen = Parts()
        // H.264 first: the M2 decodes it in hardware, and it needs no conversion to MP4.
        // Above 1080 YouTube has no H.264, and asking for it first would quietly give 1080 again.
        let format = (h > 1080 ? "bv*[height>1080][height<=\(h)]+ba[ext=m4a]/" : "") + "bv*[height<=\(h)][vcodec^=avc1]+ba[ext=m4a]/bv*[height<=\(h)]+ba/b[height<=\(h)]/b"
        do {
            try await steady { try await run(.ytdlp, common + ["-f", format, "--merge-output-format", "mp4", "--continue", "--retries", "15", "--fragment-retries", "15", "--retry-sleep", "http:exp=1:20", "--retry-sleep", "fragment:exp=1:20", "--socket-timeout", "20", "--concurrent-fragments", "2",
                                            "--newline", "--progress", "--progress-template", "download:PULSO %(info.format_id)s %(progress._percent_str)s", "-o", folder.appending(path: name + ".%(ext)s").path, "--", v.link]) { line in
                let p = line.split(separator: " ")
                guard p.count >= 3, p[0] == "PULSO", let pct = Double(p[2].replacingOccurrences(of: "%", with: "")) else { return }
                progress?(seen.update(String(p[1]), pct / 100))
            } }
        } catch let e as PulsoError { throw explain(e, v.link) }
        guard FileManager.default.fileExists(atPath: out.path) else { throw PulsoError("The download finished but no video file was created.") }
        progress?(1); return out
    }

    /// Whether the internet connection was lost, as opposed to a site saying no. A refusal is never asked again.
    static func dropped(_ message: String) -> Bool {
        let m = message.lowercased()
        guard !["not a bot", "429", "too many requests", "403", "sign in", "private", "drm", "unavailable"].contains(where: m.contains) else { return false }
        return ["connection refused", "connection reset", "failed to establish", "timed out", "resolve", "network is unreachable", "network is down", "remote end closed", "connection aborted", "incompleteread", "no route to host"].contains(where: m.contains)
    }
    /// Goes on after a lost connection. What was already downloaded is kept, so it continues from there.
    static func steady<T>(_ pauses: [Double] = [5, 15, 30, 60, 60], _ work: () async throws -> T) async throws -> T {
        for p in pauses { do { return try await work() } catch let e as PulsoError where dropped(e.message) { log("connection lost, going on in \(Int(p)) s"); try await Task.sleep(for: .seconds(p)) } }
        return try await work()
    }

    /// Video arrives first and is most of the data; the audio track follows.
    private final class Parts: @unchecked Sendable {
        let lock = NSLock(); var order: [String] = []
        func update(_ id: String, _ f: Double) -> Double { lock.withLock { if !order.contains(id) { order.append(id) }; return order.first == id ? f * 0.92 : 0.92 + f * 0.07 } }
    }

    // MARK: Being a polite guest

    /// How long PULSO leaves a site alone after it refused. Asking again sooner can make the limit last longer.
    static let rest = 3600.0
    private static var limitFile: URL { Paths.home.appending(path: "site-limits.json") }
    /// All of a site's addresses count as one: youtu.be and m.youtube.com are YouTube.
    static func site(_ link: String) -> String {
        let h = URL(string: link)?.host()?.lowercased() ?? ""; if h == "youtu.be" || h == "youtube.com" || h.hasSuffix(".youtube.com") || h.hasSuffix("youtube-nocookie.com") { return "youtube.com" }
        return h.split(separator: ".").suffix(2).joined(separator: ".")
    }
    static func key(_ link: String) -> String { SHA256.hash(data: Data(link.trimmingCharacters(in: .whitespacesAndNewlines).utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() }
    static func refused(_ link: String, at: Date = Date()) { guard !site(link).isEmpty else { return }; var l = limits(); l[site(link)] = at; try? FileManager.default.createDirectory(at: Paths.home, withIntermediateDirectories: true); try? JSONEncoder().encode(l).write(to: limitFile, options: .atomic) }
    private static func limits() -> [String: Date] { (try? JSONDecoder().decode([String: Date].self, from: Data(contentsOf: limitFile))) ?? [:] }
    static let limitText = "is limiting downloads from this internet connection"
    /// The person can still use a file from their Mac, so screens offer that next to this message.
    public static func isLimit(_ message: String) -> Bool { message.contains(limitText) }
    static func limited(_ link: String, until: Date) -> PulsoError {
        PulsoError("\(site(link) == "youtube.com" ? "YouTube" : site(link).isEmpty ? "The site" : site(link)) \(limitText) for now. The video itself may be fine. PULSO leaves the site alone until \(until.formatted(date: .omitted, time: .shortened)), because asking again sooner can make it last longer. A video file you already have can be opened now.")
    }
    static func mayAsk(_ link: String, now: Date = Date()) throws { if let t = limits()[site(link)], now.timeIntervalSince(t) < rest, now >= t { throw limited(link, until: t.addingTimeInterval(rest)) } }

    static func explain(_ e: PulsoError, _ link: String = "") -> PulsoError {
        let m = e.message.lowercased(), hint = " If you have the right to use this video, record or export it yourself and import the file."
        log("yt-dlp: \(e.message)")
        if m.contains("not installed") { return e }
        if m.contains("drm") { return PulsoError("This video is copy-protected, so PULSO cannot import it." + hint) }
        if m.contains("not a bot") || m.contains("429") || m.contains("too many requests") { refused(link); return limited(link, until: Date().addingTimeInterval(rest)) }
        if m.contains("private") || m.contains("sign in") || m.contains("login") || m.contains("members-only") || m.contains("subscriber") { return PulsoError("This video needs an account or permission to view." + hint) }
        // The page answered but left the video out, which happens when the connection drops midway.
        if m.contains("no video formats") { return PulsoError("The site did not send the video this time. Check your internet connection and try again in a minute.") }
        if m.contains("unsupported url") || m.contains("no video") { return PulsoError("No video was found at that link. Check that it opens a page with a single video.") }
        if m.contains("unavailable") || m.contains("removed") || m.contains("404") { return PulsoError("This video is unavailable. It may have been removed or blocked in your region.") }
        if m.contains("unsupported url") { return PulsoError("PULSO does not recognise that site." + hint) }
        if m.contains("resolve") || m.contains("timed out") || m.contains("network") || m.contains("connection") || m.contains("connect") { return PulsoError("Could not reach the site. Check your internet connection and try again.") }
        return PulsoError("The site refused the download. \(e.message.split(separator: "|").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? "")")
    }
}

public enum Setup {
    public struct Release: Sendable { public var version: String; public var url: URL; public var size: Int; public var sha256: String }

    /// The official build, downloaded by itself so nothing in Homebrew is upgraded along the way.
    public static func latestYtDlp() async throws -> Release {
        struct Asset: Decodable { let name: String, size: Int, browser_download_url: URL, digest: String? }
        struct R: Decodable { let tag_name: String, assets: [Asset] }
        let (d, _) = try await URLSession.shared.data(from: URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!)
        let r = try JSONDecoder().decode(R.self, from: d)
        guard let a = r.assets.first(where: { $0.name == "yt-dlp_macos" }), let g = a.digest, g.hasPrefix("sha256:") else { throw PulsoError("Could not find the yt-dlp download.") }
        return Release(version: r.tag_name, url: a.browser_download_url, size: a.size, sha256: String(g.dropFirst(7)))
    }
    public static func install(_ r: Release) async throws {
        let (f, _) = try await URLSession.shared.download(from: r.url)
        guard SHA256.hash(data: try Data(contentsOf: f, options: .alwaysMapped)).map({ String(format: "%02x", $0) }).joined() == r.sha256.lowercased() else { throw PulsoError("The yt-dlp download did not match its checksum, so it was not installed.") }
        try FileManager.default.createDirectory(at: Paths.tools, withIntermediateDirectories: true)
        let dst = Paths.tools.appending(path: "yt-dlp")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        if FileManager.default.fileExists(atPath: dst.path) { _ = try FileManager.default.replaceItemAt(dst, withItemAt: f) } else { try FileManager.default.moveItem(at: f, to: dst) }
    }
}
