import Foundation

public struct MediaInfo: Codable, Hashable, Sendable {
    public var duration = 0.0
    /// Display size, after rotation and pixel aspect ratio.
    public var width = 0, height = 0
    public var fps = 0.0
    public var videoCodec = "", audioCodec = ""
    public var audioDuration = 0.0, videoDuration = 0.0
    public var frames = 0
    public var hasVideo: Bool { !videoCodec.isEmpty }
    public var hasAudio: Bool { !audioCodec.isEmpty }
}

public func probe(_ url: URL, countFrames: Bool = false) async throws -> MediaInfo {
    guard FileManager.default.fileExists(atPath: url.path) else { throw PulsoError("File not found: \(url.path)") }
    if (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) == 0 { throw PulsoError("\(url.lastPathComponent) is empty.") }
    let r: RunResult
    do { r = try await run(.ffprobe, ["-v", "error", "-print_format", "json", "-show_format", "-show_streams"] + (countFrames ? ["-count_packets"] : []) + [url.path]) } catch is CancellationError { throw CancellationError() } catch {
        log("probe: \(error)"); throw PulsoError("\(url.lastPathComponent) could not be read. It may be damaged, unfinished or not a video.")
    }
    struct Side: Decodable { let rotation: Double? }
    struct Disp: Decodable { let attached_pic: Int? }
    struct Stream: Decodable {
        let codec_type: String?, codec_name: String?, width: Int?, height: Int?, avg_frame_rate: String?, r_frame_rate: String?
        let duration: String?, nb_read_packets: String?, sample_aspect_ratio: String?, side_data_list: [Side]?, disposition: Disp?
    }
    struct Format: Decodable { let duration: String? }
    struct Root: Decodable { let streams: [Stream]?, format: Format? }
    let root = try JSONDecoder().decode(Root.self, from: r.out)
    func rate(_ s: String?) -> Double { let p = (s ?? "").split(separator: "/").compactMap { Double($0) }; return p.count == 2 && p[1] > 0 ? p[0] / p[1] : 0 }
    var m = MediaInfo()
    m.duration = Double(root.format?.duration ?? "") ?? 0
    if let v = root.streams?.first(where: { $0.codec_type == "video" && $0.disposition?.attached_pic != 1 }) {
        m.videoCodec = v.codec_name ?? "?"
        m.width = v.width ?? 0; m.height = v.height ?? 0
        let sar = (v.sample_aspect_ratio ?? "").split(separator: ":").compactMap { Double($0) }
        if sar.count == 2, sar[0] > 0, sar[1] > 0, sar[0] != sar[1] { m.width = Int((Double(m.width) * sar[0] / sar[1]).rounded()) }
        let rot = Int(abs(v.side_data_list?.compactMap(\.rotation).first ?? 0))
        if rot == 90 || rot == 270 { swap(&m.width, &m.height) }
        m.fps = rate(v.avg_frame_rate) > 0 ? rate(v.avg_frame_rate) : rate(v.r_frame_rate)
        m.videoDuration = Double(v.duration ?? "") ?? m.duration
        m.frames = Int(v.nb_read_packets ?? "") ?? 0
    }
    if let a = root.streams?.first(where: { $0.codec_type == "audio" }) {
        m.audioCodec = a.codec_name ?? "?"; m.audioDuration = Double(a.duration ?? "") ?? m.duration
    }
    return m
}

/// Mono 16 kHz speech audio used by every analysis stage.
public func extractAudio(_ src: URL, to dst: URL, duration: Double, progress: (@Sendable (Double) -> Void)? = nil) async throws {
    // aresample=async fills timestamp gaps, so positions in the WAV match positions in the video.
    try await ffmpeg(["-i", src.path, "-map", "0:a:0", "-vn", "-ac", "1", "-ar", "16000", "-af", "aresample=async=1:first_pts=0", "-c:a", "pcm_s16le", dst.path], duration: duration, progress: progress)
}

/// Black sections, in source time.
func blackSections(_ src: URL, start: Double, duration: Double, dark: Double = 0.98) async throws -> [ClosedRange<Double>] {
    let e = try await run(.ffmpeg, ["-hide_banner", "-nostdin", "-nostats", "-skip_frame", "noref", "-ss", String(format: "%.3f", start), "-t", String(format: "%.3f", duration), "-i", src.path,
                                    "-map", "0:V:0", "-vf", "fps=15,scale=270:-2,blackdetect=d=0.25:pix_th=0.06:pic_th=\(dark)", "-an", "-f", "null", "-"]).err
    return e.split(separator: "\n").compactMap { l in
        func v(_ k: String) -> Double? { l.range(of: k).flatMap { Double(l[$0.upperBound...].prefix { $0.isNumber || $0 == "." }) } }
        guard let a = v("black_start:"), let b = v("black_end:"), b >= a else { return nil }
        return (start + a)...(start + b)
    }
}

/// Remembers where a recording is black, block by block, so neighbouring clips do not search the same footage again.
actor DarkMap {
    private var known: [Int: [ClosedRange<Double>]] = [:]
    func sections(_ u: URL, _ a: Double, _ b: Double, duration: Double) async throws -> [ClosedRange<Double>] {
        let block = 30.0; var all: [ClosedRange<Double>] = []
        for k in Int(a / block)...Int(max(a, b - 0.001) / block) {
            if known[k] == nil { let from = Double(k) * block; known[k] = try await blackSections(u, start: from, duration: min(block + 0.3, max(0.1, duration - from))) }
            all += known[k]!
        }
        // A fade that crosses from one block into the next is one fade.
        let joined = all.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: [ClosedRange<Double>]()) { o, r in if let l = o.last, r.lowerBound <= l.upperBound + 0.1 { o[o.count - 1] = l.lowerBound...max(l.upperBound, r.upperBound) } else { o.append(r) } }
        return joined.filter { $0.upperBound > a && $0.lowerBound < b }
    }
}

/// 8:10 or 1:02:03.
func clock(_ s: Double) -> String { let t = Int(s); return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60) }
