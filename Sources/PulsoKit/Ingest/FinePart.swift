import CoreVideo
import Foundation

/// The seconds of one clip in the largest picture the site offers. A vertical crop uses a third of the picture, so a 1080 recording is
/// enlarged almost twice, while the whole recording in 4K would be many gigabytes. Any failure means the clip is made from the file that is there.
public actor FinePart {
    public static let shared = FinePart()
    struct Format: Decodable { let url: String?, width: Int?, height: Int?, fps: Double?, vcodec: String?, tbr: Double?, `protocol`: String?, http_headers: [String: String]?, dynamic_range: String? }
    private struct Info: Decodable { let formats: [Format]? }
    /// The addresses a site gives out stay good for some hours, so one question is enough for all clips of a recording.
    private var known: [String: (at: Date, all: [Format])] = [:]
    private var refused: [String: Date] = [:]

    private func formats(_ link: String) async throws -> [Format] {
        if let k = known[link], Date().timeIntervalSince(k.at) < 3 * 3600 { return k.all }
        try RemoteSource.mayAsk(link)
        let r: RunResult
        do { r = try await run(.ytdlp, RemoteSource.common + ["-J", "--", link]) } catch let e as PulsoError { throw RemoteSource.explain(e, link) }
        let all = try JSONDecoder().decode(Info.self, from: r.out).formats ?? []; known[link] = (Date(), all); return all
    }
    /// The smallest picture that is large enough, otherwise the largest. Nil when the recording at hand is already as good.
    static func choose(_ all: [Format], need: Double, have: MediaInfo) -> Format? {
        let shape = Double(have.width) / Double(max(1, have.height))
        let fit = all.filter { f in
            guard let w = f.width, let h = f.height, f.url != nil, f.protocol == "https", let c = f.vcodec, c != "none", !c.hasPrefix("av01"), (f.dynamic_range ?? "SDR") == "SDR" else { return false }
            return h > have.height * 5 / 4 && abs(Double(w) / Double(h) / shape - 1) < 0.01 && abs((f.fps ?? have.fps) - have.fps) < 1.1
        }
        let sizes = fit.sorted { ($0.height!, -($0.tbr ?? 0)) < ($1.height!, -($1.tbr ?? 0)) }
        guard let top = sizes.last?.height else { return nil }
        let height = sizes.first { Double($0.height!) >= need * Double(have.height) * 0.97 }?.height ?? top
        return sizes.first { $0.height == height }
    }
    /// How much a job enlarges the recording. 1 or less loses nothing.
    static func enlargement(_ j: RenderJob) -> Double {
        let c = ClipRenderer.visibleFraction(j.info, j.settings.size), z = j.settings.framing == .manual ? max(1, j.settings.manualZoom ?? 1) : 1
        guard j.settings.framing != .blur, j.settings.framing != .original else { return Double(j.settings.size.width) / Double(max(1, j.info.width)) }
        return Double(j.settings.size.height) / (c.height * Double(max(1, j.info.height))) * z
    }

    /// A file that begins exactly where the clip does, or nil.
    public func fetch(_ j: RenderJob, link: String, to folder: URL) async throws -> URL? {
        let need = Self.enlargement(j); guard j.settings.fine, need > 1.15, j.info.fps > 0 else { return nil }
        if let d = refused[link], Date().timeIntervalSince(d) < 1800 { return nil }
        let began = Date()
        do {
            guard let f = Self.choose(try await formats(link), need: need, have: j.info), let u = f.url else { return nil }
            let out = folder.appending(path: "fine-\(UUID().uuidString).mp4"), span = j.span + 0.6
            let head = (f.http_headers ?? [:]).map { "\($0): \($1)\r\n" }.joined()
            let args = ["-hide_banner", "-nostdin", "-loglevel", "error", "-y", "-headers", head, "-rw_timeout", "20000000", "-reconnect", "1", "-reconnect_streamed", "1", "-reconnect_on_network_error", "1", "-reconnect_delay_max", "8",
                        "-ss", String(format: "%.4f", j.start), "-i", u, "-t", String(format: "%.4f", span), "-map", "0:V:0", "-an", "-c:v", "hevc_videotoolbox", "-b:v", f.height! > 1500 ? "45M" : "28M", "-tag:v", "hvc1", "-pix_fmt", "nv12", out.path]
            do {
                // Waiting much longer than the clip lasts is not worth the difference.
                try await withThrowingTaskGroup(of: Void.self) { g in
                    g.addTask { _ = try await run(.ffmpeg, args) }
                    g.addTask { try await Task.sleep(for: .seconds(max(150, span * 3))); throw PulsoError("it took too long") }
                    try await g.next(); g.cancelAll()
                }
                guard try Self.same(out, j) else { throw PulsoError("it does not match the recording") }
            } catch { try? FileManager.default.removeItem(at: out); throw error }
            log("fine part: \(f.width!)x\(f.height!) for \(Int(j.start)) s, \(Int(span)) s long, fetched in \(Int(Date().timeIntervalSince(began))) s"); return out
        } catch {
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            // The address holds the person's network address, so only the reason is written down.
            let why = "\((error as? PulsoError)?.message ?? error.localizedDescription)".replacingOccurrences(of: #"https?://\S+"#, with: "the site", options: .regularExpression)
            log("fine part: not used, \(why.prefix(200))"); refused[link] = Date(); known[link] = nil; return nil
        }
    }
    /// The same pictures at the same moments. A recording can be cut again by its owner after it was downloaded.
    static func same(_ part: URL, _ j: RenderJob) throws -> Bool {
        var worst = 0.0
        for at in [0.0, j.span * 0.5, max(0, j.span - 1)] {
            let a = try grey(part, at), b = try grey(j.source, j.start + at); guard !a.isEmpty, a.count == b.count else { return false }
            worst = max(worst, zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count))
        }
        return worst < 9
    }
    private static func grey(_ u: URL, _ at: Double) throws -> [UInt8] {
        let r = try FrameReader(u, start: at, duration: 0.5, width: 96, height: 54, fps: 10); guard let b = try r.next() else { return [] }
        CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        let p = CVPixelBufferGetBaseAddressOfPlane(b, 0)!.assumingMemoryBound(to: UInt8.self), s = CVPixelBufferGetBytesPerRowOfPlane(b, 0)
        return (0..<54).flatMap { y in (0..<96).map { p[y * s + $0] } }
    }
}
