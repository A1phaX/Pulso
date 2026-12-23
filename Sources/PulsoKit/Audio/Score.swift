import Foundation

public enum MusicMood: String, Codable, CaseIterable, Sendable {
    case cinematic, emotional, motivational, peaceful, dramatic, energetic, gaming, documentary, ambient, comedy, minimalist, professional
    public var tempo: Double { switch self { case .cinematic: 72; case .emotional: 68; case .motivational: 96; case .peaceful: 60; case .dramatic: 80; case .energetic: 124; case .gaming: 140; case .documentary: 84; case .ambient: 54; case .comedy: 112; case .minimalist: 76; case .professional: 104 } }
}

/// Writes instrumental music on this Mac. Nothing is sampled or downloaded, so there is no licence to clear and it works offline.
public enum Score {
    struct Part { var pad = 0.0, keys = 0.0, bass = 0.0, pluck = 0.0, strings = 0.0, kick = 0.0, snare = 0.0, hat = 0.0, low = 0.0 }
    /// Chords as semitones above the key note, four bars that repeat.
    private static func plan(_ m: MusicMood) -> (key: Int, chords: [[Int]], part: Part, bright: Double, swing: Double) {
        let minor = [[0, 3, 7], [8, 12, 15], [3, 7, 10], [10, 14, 17]], warm = [[0, 4, 7], [9, 12, 16], [5, 9, 12], [7, 11, 14]], open = [[0, 4, 7], [7, 11, 14], [9, 12, 16], [5, 9, 12]]
        switch m {
        case .cinematic: return (45, minor, Part(pad: 0.9, keys: 0.35, bass: 0.5, strings: 0.7, low: 0.5), 0.4, 0)
        case .emotional: return (48, [[0, 4, 7], [4, 7, 11], [9, 12, 16], [5, 9, 12]], Part(pad: 0.6, keys: 0.9, bass: 0.3, strings: 0.45), 0.45, 0)
        case .motivational: return (48, open, Part(pad: 0.6, keys: 0.6, bass: 0.7, pluck: 0.5, strings: 0.4, kick: 0.6, snare: 0.35, hat: 0.2), 0.6, 0)
        case .peaceful: return (50, [[0, 4, 7], [5, 9, 12], [0, 4, 7], [7, 11, 14]], Part(pad: 0.8, keys: 0.5), 0.3, 0)
        case .dramatic: return (41, [[0, 3, 7], [0, 3, 8], [1, 5, 8], [0, 3, 7]], Part(pad: 0.7, bass: 0.8, strings: 0.9, kick: 0.6, low: 0.8), 0.5, 0)
        case .energetic: return (45, [[0, 3, 7], [8, 12, 15], [3, 7, 10], [10, 14, 17]], Part(pad: 0.35, bass: 0.9, pluck: 0.8, kick: 1, snare: 0.7, hat: 0.6), 0.85, 0)
        case .gaming: return (40, [[0, 3, 7], [0, 3, 7], [8, 12, 15], [10, 14, 17]], Part(pad: 0.3, bass: 1, pluck: 0.9, kick: 1, snare: 0.8, hat: 0.7), 1, 0)
        case .documentary: return (46, [[0, 3, 7], [5, 8, 12], [8, 12, 15], [7, 10, 14]], Part(pad: 0.6, keys: 0.45, bass: 0.4, pluck: 0.4), 0.45, 0)
        case .ambient: return (43, [[0, 7, 14], [5, 12, 16], [0, 7, 14], [-2, 5, 12]], Part(pad: 1), 0.22, 0)
        case .comedy: return (55, [[0, 4, 7], [9, 13, 16], [2, 5, 9], [7, 11, 14]], Part(bass: 0.8, pluck: 1, snare: 0.2, hat: 0.3), 0.7, 0.16)
        case .minimalist: return (52, warm, Part(pad: 0.3, keys: 0.8), 0.35, 0)
        case .professional: return (50, warm, Part(pad: 0.5, keys: 0.35, bass: 0.5, pluck: 0.5, kick: 0.45, hat: 0.25), 0.55, 0)
        }
    }

    static let rate = 48000.0

    /// Stereo samples, left and right. The same mood, tempo and seed always give the same music.
    static func samples(_ mood: MusicMood, tempo: Double? = nil, duration: Double, seed: Int = 1) -> (left: [Float], right: [Float]) {
        let n = Int(duration * rate), p = plan(mood), beat = 60 / min(190, max(40, tempo ?? mood.tempo)), bar = beat * 4
        var L = [Float](repeating: 0, count: n), R = L, sendL = L, sendR = L, dice = Dice(seed), hiss: UInt32 = 0x1234567
        let key = p.key + [0, 2, -2, 3, -3, 5][abs(seed) % 6]
        func hz(_ note: Int) -> Double { 440 * pow(2, Double(note - 69) / 12) }
        func white() -> Double { hiss ^= hiss << 13; hiss ^= hiss >> 17; hiss ^= hiss << 5; return Double(hiss) / Double(UInt32.max) * 2 - 1 }

        /// A voice made of a few overtones. `fall` is how fast it dies away, 0 for held notes.
        func tone(_ f: Double, _ at: Double, _ long: Double, _ gain: Double, attack: Double, release: Double, fall: Double, overtones: [Double], pan: Double, room: Double, detune: Double = 0, vibrato: Double = 0) {
            let a = max(0, Int(at * rate)), b = min(n, Int((at + long + release) * rate)); guard a < b, gain > 0 else { return }
            let gl = Float(gain * cos((pan + 1) * .pi / 4)), gr = Float(gain * sin((pan + 1) * .pi / 4)), send = Float(room)
            for (h, amp) in overtones.enumerated() where amp > 0 && f * Double(h + 1) < 15000 {
                let fh = f * Double(h + 1) * (1 + detune), w = 2 * Double.pi * fh / rate, die = fall * (1 + Double(h) * 0.7)
                // A rotating pair instead of sin() for every sample. Ten times faster.
                var x = cos(Double(h) * 1.7), y = sin(Double(h) * 1.7); let cw = cos(w), sw = sin(w)
                var env = 1.0; let k = exp(-die / rate)
                for i in a..<b {
                    let s = Double(i - a) / rate; (x, y) = (x * cw - y * sw, x * sw + y * cw); env *= k
                    var e = min(1, s / attack); if s > long { e *= max(0, 1 - (s - long) / release) }
                    var v = y * amp * env * e * e * (3 - 2 * e)
                    if vibrato > 0 { v *= 1 + vibrato * sin(s * 31) }
                    let q = Float(v); L[i] += q * gl; R[i] += q * gr; sendL[i] += q * gl * send; sendR[i] += q * gr * send
                }
            }
        }
        func drum(_ kind: Int, _ at: Double, _ gain: Double) {
            let a = max(0, Int(at * rate)), long = [0.32, 0.2, 0.05][kind], b = min(n, a + Int(long * rate)); guard a < b, gain > 0 else { return }
            var phase = 0.0, low = 0.0
            for i in a..<b {
                let s = Double(i - a) / rate; var v = 0.0
                switch kind {
                case 0: phase += 2 * .pi * (46 + 95 * exp(-s * 34)) / rate; v = sin(phase) * exp(-s * 11) + white() * exp(-s * 300) * 0.12
                case 1: let w = white(); low += (w - low) * 0.42; v = low * exp(-s * 21) * 0.9 + sin(2 * .pi * 185 * s) * exp(-s * 32) * 0.45
                default: let w = white(); low += (w - low) * 0.5; v = (w - low) * exp(-s * 75) * 0.5 }
                v *= min(1, s * 900) * min(1, Double(b - i) / 200); let q = Float(v * gain)
                L[i] += q; R[i] += q; if kind == 1 { sendL[i] += q * 0.25; sendR[i] += q * 0.25 }
            }
        }

        let bright = p.bright, padTone = [1, 0.45 * bright + 0.12, 0.3 * bright, 0.18 * bright, 0.1 * bright], keyTone = [1, 0.42, 0.2 + 0.2 * bright, 0.12 * bright, 0.09 * bright, 0.05 * bright]
        let stringTone = [1, 0.6, 0.42, 0.3, 0.2, 0.13, 0.08].map { $0 * (0.6 + bright * 0.4) }, pluckTone = [1, 0.7 * bright, 0.5 * bright, 0.35 * bright, 0.2 * bright]
        let scale = p.chords[0].contains(3) ? [0, 2, 3, 7, 10] : [0, 2, 4, 7, 9]
        // A short tune that comes back, so the piece sounds written and not random.
        let motif = (0..<8).map { _ in (rest: dice.unit() < 0.34, step: Int(dice.between(0, 5))) }
        let bars = Int((duration / bar).rounded(.up)), figure = (0..<8).map { _ in Int(dice.between(0, 3)) }
        for b in 0..<bars {
            let t = Double(b) * bar, chord = p.chords[b % 4], along = Double(b) / Double(max(1, bars - 1)), last = b == bars - 1
            // Instruments come in one after another and the ending thins out.
            func on(_ from: Double) -> Double { along >= from || bars < 4 ? (last && bars > 2 ? 0.5 : 1) : 0 }
            for (k, c) in chord.enumerated() {
                if p.part.pad > 0 { for (j, dt) in [-0.0022, 0.0022].enumerated() { tone(hz(key + 12 + c), t, bar * 0.98, p.part.pad * 0.050, attack: min(1.4, bar * 0.4), release: 1.1, fall: 0, overtones: padTone, pan: j == 0 ? -0.55 : 0.55, room: 0.6, detune: dt) } }
                if p.part.strings > 0 { tone(hz(key + 24 + c), t, bar * 0.95, p.part.strings * 0.026 * on(0.25), attack: 0.5, release: 0.8, fall: 0, overtones: stringTone, pan: Double(k - 1) * 0.5, room: 0.7, vibrato: 0.05) }
            }
            if p.part.low > 0, b % 2 == 0 { tone(hz(key - 12), t, bar * 1.6, p.part.low * 0.12, attack: 0.02, release: 1.2, fall: 0.8, overtones: [1, 0.3], pan: 0, room: 0.3) }
            for h in 0..<8 {
                let at = t + Double(h) * beat / 2 + (h % 2 == 1 ? p.swing * beat / 2 : 0), soft = dice.between(0.75, 1)
                if p.part.keys > 0, p.part.keys < 0.7 || h % 2 == 0 || b % 2 == 1 { let c = chord[(figure[h] + h) % 3]; tone(hz(key + 24 + c), at, beat * 0.6, p.part.keys * 0.085 * soft * (h == 0 ? 1.2 : 0.8), attack: 0.006, release: 1.4, fall: 1.5, overtones: keyTone, pan: Double(h % 4) * 0.18 - 0.27, room: 0.45) }
                if p.part.keys >= 0.45, b % 2 == 1 || along > 0.4, !motif[h].rest, h % 2 == 0 { tone(hz(key + 36 + scale[motif[h].step]), at, beat, p.part.keys * 0.055 * on(0.2), attack: 0.008, release: 1.8, fall: 1.1, overtones: keyTone, pan: 0.2, room: 0.7) }
                if p.part.pluck > 0 { tone(hz(key + 24 + chord[figure[h]] + (h % 3 == 2 ? 12 : 0)), at, beat * 0.3, p.part.pluck * 0.06 * soft * on(0.12), attack: 0.004, release: 0.25, fall: 5.5, overtones: pluckTone, pan: h % 2 == 0 ? -0.35 : 0.35, room: 0.3) }
                if p.part.bass > 0, h % 2 == 0 || bright > 0.8 { tone(hz(key + chord[0] - (key + chord[0] > 50 ? 12 : 0)), at, beat * 0.42, p.part.bass * 0.15 * (h == 0 ? 1 : 0.75), attack: 0.008, release: 0.12, fall: 1.6, overtones: [1, 0.4 * bright + 0.1, 0.22 * bright], pan: 0, room: 0.04) }
                if h % 2 == 0, bright > 0.8 || h % 4 == 0 { drum(0, at, p.part.kick * 0.42 * on(0.12)) }
                if h % 4 == 2 { drum(1, at, p.part.snare * 0.26 * on(0.2)) }
                drum(2, at, p.part.hat * (h % 2 == 1 ? 0.2 : 0.1) * soft * on(0.2))
            }
        }
        reverb(&L, sendL, [1557, 1617, 1491, 1422], wet: 0.34); reverb(&R, sendR, [1580, 1640, 1514, 1445], wet: 0.34)
        // Even level, gentle ceiling, and quiet at both ends.
        var peak: Float = 0.0001; for i in 0..<n { peak = max(peak, abs(L[i]), abs(R[i])) }
        let up = 0.9 / peak, inN = Int(0.08 * rate), outN = max(1, min(n / 3, Int(1.8 * rate)))
        for i in 0..<n { let f = min(1, Float(i) / Float(inN)) * min(1, Float(n - i) / Float(outN)); L[i] = tanhf(L[i] * up * 1.15) * 0.84 * f; R[i] = tanhf(R[i] * up * 1.15) * 0.84 * f }
        return (L, R)
    }

    /// Four combs and two all-passes: the classic small hall.
    private static func reverb(_ out: inout [Float], _ send: [Float], _ combs: [Int], wet: Float) {
        var sum = [Float](repeating: 0, count: out.count)
        for c in combs { var buf = [Float](repeating: 0, count: c), j = 0, damp: Float = 0; for i in send.indices { let y = buf[j]; damp += (y - damp) * 0.55; buf[j] = send[i] + damp * 0.84; sum[i] += y; j += 1; if j == c { j = 0 } } }
        for d in [556, 225] { var buf = [Float](repeating: 0, count: d), j = 0; for i in sum.indices { let b = buf[j], x = sum[i]; buf[j] = x + b * 0.5; sum[i] = b - x * 0.5; j += 1; if j == d { j = 0 } } }
        for i in out.indices { out[i] += sum[i] * wet * 0.5 }
    }

    /// Short sounds for emphasis.
    static func effect(_ k: SoundCue.Kind) -> [Float] {
        var hiss: UInt32 = 0x2468ACE
        func white() -> Double { hiss ^= hiss << 13; hiss ^= hiss >> 17; hiss ^= hiss << 5; return Double(hiss) / Double(UInt32.max) * 2 - 1 }
        let long = switch k { case .whoosh: 0.7; case .impact: 1.6; case .riser: 1.5; case .tick: 0.08 }, n = Int(long * rate)
        var out = [Float](repeating: 0, count: n), a = 0.0, b = 0.0, ph = 0.0
        for i in 0..<n {
            let s = Double(i) / rate, x = s / long; var v = 0.0
            switch k {
            case .whoosh: let c = 0.02 + 0.22 * sin(.pi * x); a += (white() - a) * c; b += (a - b) * c * 0.35; v = (a - b) * pow(sin(.pi * pow(x, 0.8)), 2) * 1.4
            case .impact: ph += 2 * .pi * (34 + 50 * exp(-s * 16)) / rate; a += (white() - a) * 0.06; v = sin(ph) * exp(-s * 3.6) + a * exp(-s * 9) * 1.2
            case .riser: ph += 2 * .pi * (180 + 620 * x * x) / rate; a += (white() - a) * (0.03 + 0.25 * x); v = (a * 1.2 + sin(ph) * 0.12) * x * x
            case .tick: ph += 2 * .pi * 1500 / rate; v = sin(ph) * exp(-s * 75)
            }
            out[i] = Float(v * min(1, s * 400) * min(1, (long - s) * 60) * 0.8)
        }
        return out
    }

    /// 16-bit stereo WAV.
    static func wav(_ l: [Float], _ r: [Float], to url: URL) throws {
        var d = Data(capacity: 44 + l.count * 4); let bytes = UInt32(l.count * 4)
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: "RIFF".utf8); put(36 + bytes); d.append(contentsOf: "WAVEfmt ".utf8); put(UInt32(16)); put(UInt16(1)); put(UInt16(2)); put(UInt32(rate)); put(UInt32(rate * 4)); put(UInt16(4)); put(UInt16(16)); d.append(contentsOf: "data".utf8); put(bytes)
        var pcm = [Int16](repeating: 0, count: l.count * 2)
        for i in l.indices { pcm[i * 2] = Int16(max(-1, min(1, l[i])) * 32767); pcm[i * 2 + 1] = Int16(max(-1, min(1, r[i])) * 32767) }
        pcm.withUnsafeBytes { d.append(contentsOf: $0) }
        try d.write(to: url)
    }
    public static func write(_ mood: MusicMood, tempo: Double? = nil, duration: Double, seed: Int = 1, to url: URL) throws { let s = samples(mood, tempo: tempo, duration: duration, seed: seed); try wav(s.left, s.right, to: url) }
}
