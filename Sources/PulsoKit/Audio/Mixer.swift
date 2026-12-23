import Foundation

/// Puts music, speech, footage sound and effects together at one loudness.
enum Mixer {
    static func mix(_ c: Composition, to out: URL, in tmp: URL, duration: Double? = nil, loudness: Double = -14) async throws {
        let p = c.sound, d = duration ?? c.duration, long = String(format: "%.4f", d)
        var inputs: [String] = [], filters: [String] = [], beds: [String] = [], voices: [String] = [], n = 0
        func input(_ a: [String]) -> Int { inputs += a; n += 1; return n - 1 }
        let even = "aresample=48000,aformat=channel_layouts=stereo"
        if let v = p.voice { let i = input(["-i", v.path]); filters.append("[\(i):a:0]\(even),atrim=0:\(long),volume=\(String(format: "%.3f", p.voiceLevel)),apad=whole_dur=\(long)[voice]"); voices.append("[voice]") }
        if p.footage > 0 {
            for s in c.shots { if case .video(let u, let from) = s.picture, try await probe(u).hasAudio {
                let i = input(["-ss", String(format: "%.4f", from), "-t", String(format: "%.4f", s.end - s.start), "-i", u.path]), ms = Int(s.start * 1000), dur = s.end - s.start
                filters.append("[\(i):a:0]\(even),volume=\(p.footage),afade=t=in:d=0.04,afade=t=out:st=\(max(0, dur - 0.06)):d=0.06,adelay=\(ms)|\(ms),apad=whole_dur=\(long)[f\(i)]"); voices.append("[f\(i)]")
            } }
        }
        var music = p.musicFile
        if music == nil, let m = p.music { let u = tmp.appending(path: "music.wav"); try Score.write(m, tempo: p.tempo, duration: d, seed: p.musicSeed, to: u); music = u }
        if let music {
            let i = input(["-stream_loop", "-1", "-i", music.path])
            filters.append("[\(i):a:0]\(even),atrim=0:\(long),volume=\(String(format: "%.3f", p.musicLevel)),afade=t=out:st=\(String(format: "%.3f", max(0, d - 1.6))):d=1.6[music]"); beds.append("[music]")
        }
        for (k, e) in p.effects.enumerated() where e.at < d {
            let u = tmp.appending(path: "fx\(k).wav"), s = Score.effect(e.kind); try Score.wav(s, s, to: u)
            let i = input(["-i", u.path]), ms = Int(max(0, e.at) * 1000); filters.append("[\(i):a:0]\(even),volume=\(String(format: "%.3f", e.level)),adelay=\(ms)|\(ms),apad=whole_dur=\(long)[x\(i)]"); beds.append("[x\(i)]")
        }
        guard !beds.isEmpty || !voices.isEmpty else { return try await ffmpeg(["-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo", "-t", long, "-c:a", "pcm_s16le", out.path]) }
        func join(_ l: [String], _ name: String) -> String { l.count == 1 ? "\(l[0])anull[\(name)]" : "\(l.joined())amix=inputs=\(l.count):normalize=0:duration=longest[\(name)]" }
        if !beds.isEmpty { filters.append(join(beds, "bed")) }
        if !voices.isEmpty { filters.append(join(voices, "talk")) }
        if !beds.isEmpty, !voices.isEmpty { // music steps back while someone speaks and returns in the pauses
            filters.append("[talk]asplit[talk1][talk2];[bed]volume=0.45[low];[low][talk2]sidechaincompress=threshold=0.02:ratio=8:attack=30:release=500[under];[talk1][under]amix=inputs=2:normalize=0:duration=longest[all]")
        } else { filters.append("[\(beds.isEmpty ? "talk" : "bed")]anull[all]") }
        let raw = tmp.appending(path: "raw.wav")
        try await ffmpeg(inputs + ["-filter_complex", filters.joined(separator: ";"), "-map", "[all]", "-t", long, "-ar", "48000", "-c:a", "pcm_f32le", raw.path])
        // Measured first and then moved by one steady gain, as clips are.
        let e = try await run(.ffmpeg, ["-hide_banner", "-nostdin", "-i", raw.path, "-af", "ebur128=peak=true", "-f", "null", "-"]).err
        func value(_ k: String) -> Double? { e.range(of: k, options: .backwards).flatMap { Double(e[$0.upperBound...].split(whereSeparator: \.isWhitespace).first ?? "") } }
        let now = value("I:") ?? -70, want = voices.isEmpty ? -16.0 : loudness
        let gain = now > -60 ? min(24, want - now) : 0
        try await ffmpeg(["-i", raw.path, "-af", "volume=\(String(format: "%.2f", gain))dB,alimiter=limit=0.8:level=false,apad=whole_dur=\(long)", "-t", long, "-ar", "48000", "-c:a", "pcm_s16le", out.path])
    }
}
