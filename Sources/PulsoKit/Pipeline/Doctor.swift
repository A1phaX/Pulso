import Foundation

public enum Doctor {
    public struct Check: Sendable { public var name: String; public var passed: Bool; public var required: Bool; public var detail: String }
    public static func run() async -> [Check] {
        var out: [Check] = []
        func add(_ n: String, _ ok: Bool, _ d: String, required: Bool = true) { out.append(Check(name: n, passed: ok, required: required, detail: d)) }
        #if arch(arm64)
        add("Apple Silicon", true, "\(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB memory")
        #else
        add("Apple Silicon", false, "This Mac has an Intel processor")
        #endif
        let v = ProcessInfo.processInfo.operatingSystemVersion
        add("macOS", v.majorVersion >= 26, "\(v.majorVersion).\(v.minorVersion), needs 26 or later")
        let free = (try? Paths.home.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0
        add("Free storage", free > 10_000_000_000, "\(free / 1_000_000_000) GB")
        for t in [Tool.ffmpeg, .ffprobe] { add(t.rawValue, t.path != nil, t.path ?? "Missing. Install with: brew install ffmpeg") }
        if Tool.ffmpeg.path != nil {
            let f = try? await PulsoKit.run(.ffmpeg, ["-hide_banner", "-f", "lavfi", "-i", "testsrc2=d=0.2", "-af", "anull", "-f", "null", "-"])
            add("FFmpeg runs", f != nil, f != nil ? "Decoding works" : "FFmpeg failed to start. Reinstall with: brew reinstall ffmpeg")
        }
        add("yt-dlp", Tool.ytdlp.path != nil, Tool.ytdlp.path ?? "Not installed. Needed for video links. Run: pulso setup", required: false)
        let js = Tool.node.path ?? Tool.deno.path
        add("JavaScript runtime", js != nil, js ?? "Not installed. YouTube links need Node 20 or Deno", required: false)
        let l = await AppleTranscriber.supportedLocales()
        add("Speech recognition", !l.isEmpty, "On device, \(l.count) languages and regions")
        let r = AppleLanguageModel().unavailableReason
        add("Language model", r == nil, r.map { $0 + " Highlights will use audio and wording only." } ?? "On device", required: false)
        return out
    }
}
