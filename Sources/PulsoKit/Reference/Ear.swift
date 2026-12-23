import Accelerate
import AVFoundation
import CoreImage
import Foundation
import SoundAnalysis

/// Measures the sound of a reference: tempo, instruments, brightness and how changes in the picture sit on it.
enum Ear {
    static let rate = 22050.0, hop = 512, size = 1024
    static var step: Double { Double(hop) / rate }

    /// How suddenly new sound arrives at each moment, and the balance between low and high.
    static func onsets(_ x: [Float]) -> (flux: [Double], centre: [Double]) {
        let half = size / 2, log2n = vDSP_Length(10); guard x.count > size * 4, let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return ([], []) }
        defer { vDSP_destroy_fftsetup(setup) }
        var window = [Float](repeating: 0, count: size); vDSP_hann_window(&window, vDSP_Length(size), Int32(vDSP_HANN_NORM))
        var last = [Float](repeating: 0, count: half), flux: [Double] = [], centre: [Double] = [], re = [Float](repeating: 0, count: half), im = re, mag = re, buf = [Float](repeating: 0, count: size)
        for at in stride(from: 0, to: x.count - size, by: hop) {
            x.withUnsafeBufferPointer { vDSP_vmul($0.baseAddress! + at, 1, window, 1, &buf, 1, vDSP_Length(size)) }
            re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { i in
                var z = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                buf.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &z, 1, vDSP_Length(half)) }
                vDSP_fft_zrip(setup, &z, 1, log2n, FFTDirection(FFT_FORWARD)); vDSP_zvmags(&z, 1, &mag, 1, vDSP_Length(half))
            } }
            var up = 0.0, top = 0.0, all = 1e-9
            for k in 1..<half { let v = log1pf(mag[k].squareRoot() * 10), d = v - last[k]; if d > 0 { up += Double(d) }; last[k] = v; let m = Double(mag[k].squareRoot()); top += m * Double(k); all += m }
            flux.append(up / Double(half)); centre.append(top / all * rate / Double(size))
        }
        return (flux, centre)
    }
    /// The accents alone, without the slow swell underneath.
    static func accents(_ f: [Double]) -> [Double] {
        let r = Int(0.4 / step); var sum = [0.0]; for v in f { sum.append(sum.last! + v) }
        return f.indices.map { i in let a = max(0, i - r), b = min(f.count, i + r + 1); return max(0, f[i] - (sum[b] - sum[a]) / Double(b - a)) }
    }
    /// Beats a minute, or nil when nothing repeats clearly.
    static func tempo(_ flux: [Double]) -> Double? {
        let a = accents(flux); guard a.count > Int(6 / step) else { return nil }
        let whole = a.reduce(0) { $0 + $1 * $1 }; guard whole > 0 else { return nil }
        func again(_ lag: Double) -> Double { let i = Int(lag), f = lag - Double(i); func r(_ n: Int) -> Double { var s = 0.0; for k in 0..<max(0, a.count - n) { s += a[k] * a[k + n] }; return s / whole * Double(a.count) / Double(max(1, a.count - n)) }; return r(i) * (1 - f) + r(i + 1) * f }
        var best = (0.0, 0.0, 0.0)
        for b in stride(from: 50.0, through: 180, by: 0.5) {
            // People tap near 110, so between a tempo and its double the more natural one wins.
            let lag = 60 / b / step, clear = again(lag), v = (clear + 0.5 * again(lag * 2) + 0.25 * again(lag * 4)) * exp(-pow(log2(b / 105), 2) / 1.6); if v > best.0 { best = (v, b, clear) }
        }
        return best.2 > 0.12 ? best.1 : nil
    }

    private final class Hearing: NSObject, SNResultsObserving, @unchecked Sendable {
        var sum: [String: Double] = [:], n = 0.0, failure: Error?
        func request(_ r: SNRequest, didProduce result: SNResult) { guard let c = result as? SNClassificationResult else { return }; n += 1; for x in c.classifications.prefix(25) where x.confidence > 0.1 { sum[x.identifier, default: 0] += x.confidence } }
        func request(_ r: SNRequest, didFailWithError e: Error) { failure = e }
    }
    static let players: [String: String] = ["piano": "piano", "electric_piano": "piano", "keyboard_musical": "keys", "organ": "organ", "synthesizer": "synthesizer", "guitar": "guitar", "acoustic_guitar": "acoustic guitar", "electric_guitar": "electric guitar", "bass_guitar": "bass", "drum": "drums", "drum_kit": "drums", "snare_drum": "drums", "bass_drum": "drums", "hi_hat": "drums", "cymbal": "cymbals", "violin_fiddle": "strings", "cello": "strings", "double_bass": "strings", "bowed_string_instrument": "strings", "orchestra": "orchestra", "flute": "flute", "trumpet": "brass", "brass_instrument": "brass", "harp": "harp", "choir_singing": "choir", "singing": "singing", "rapping": "rap", "plucked_string_instrument": "plucked strings", "marimba_xylophone": "marimba", "bell": "bells"]
    static func hear(_ wav: URL) async throws -> [String: Double] {
        let analyzer = try SNAudioFileAnalyzer(url: wav), req = try SNClassifySoundRequest(classifierIdentifier: .version1), h = Hearing()
        req.windowDuration = CMTime(seconds: 1.5, preferredTimescale: 16000); req.overlapFactor = 0
        try analyzer.add(req, withObserver: h); await withTaskCancellationHandler { _ = await analyzer.analyze() } onCancel: { analyzer.cancelAnalysis() }
        try Task.checkCancellation(); if let e = h.failure { throw e }
        return h.sum.mapValues { $0 / max(1, h.n) }
    }

    static func measure(_ wav: URL, changes: [Double]) async throws -> ReferenceDNA.Sound? {
        let f = try AVAudioFile(forReading: wav); guard f.length > AVAudioFramePosition(rate), let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)) else { return nil }
        try f.read(into: b); let x = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
        let levels = try measureLoudness(wav).map(Double.init), sorted = levels.sorted(); guard let top = sorted.last, top > -60 else { return nil }
        var s = ReferenceDNA.Sound(); let (flux, centre) = onsets(x), heard = try await hear(wav)
        s.music = max(heard["music"] ?? 0, heard["singing"] ?? 0); s.speech = heard["speech"] ?? 0
        s.energy = sorted[sorted.count / 2]; s.range = sorted[sorted.count * 9 / 10] - sorted[sorted.count / 5]; s.quiet = Double(levels.filter { $0 < top - 35 }.count) / Double(levels.count)
        s.brightness = Look.middle(centre)
        var names: [String: Double] = [:]; for (k, v) in heard { if let p = players[k] { names[p] = max(names[p] ?? 0, v) } }
        s.instruments = names.filter { $0.value > 0.1 }.sorted { $0.value > $1.value }.prefix(4).map(\.key)
        if s.music >= 0.2 { s.tempo = tempo(flux) }
        // Without drums or strong swings in level, the quick notes are an accompaniment and the beat people feel is half as fast.
        if let t = s.tempo, t >= 110, s.range < 6, !s.instruments.contains("drums"), !s.instruments.contains("rap") { s.tempo = t / 2 }
        let a = accents(flux), strong = a.sorted()[max(0, a.count * 93 / 100 - 1)], near = Int(0.09 / step)
        func accented(_ t: Double) -> Bool { let i = Int(t / step); return i < a.count && a[max(0, i - near)...min(a.count - 1, i + near)].contains { $0 >= strong } }
        if changes.count >= 4, s.music >= 0.2 { s.onBeat = Double(changes.filter(accented).count) / Double(changes.count); let probe = stride(from: 0.2, to: Double(a.count) * step - 0.2, by: 0.13).map { $0 }; s.chance = Double(probe.filter(accented).count) / Double(max(1, probe.count)) }
        s.mood = mood(s); return s
    }
    static func mood(_ s: ReferenceDNA.Sound) -> MusicMood {
        let t = s.tempo ?? 60, has = { (n: String) in s.instruments.contains(n) }, drums = has("drums") || has("rap")
        if t >= 118, s.energy > -26 { return has("synthesizer") && drums && t >= 128 ? .gaming : .energetic }; if !drums, t >= 100, has("plucked strings") || has("marimba") || has("guitar") { return .comedy }
        if drums, t >= 128 { return has("synthesizer") ? .gaming : .energetic }; if drums, t >= 108 { return .energetic }; if drums, t >= 86 { return .motivational }
        if has("piano"), !has("strings"), !has("orchestra") { return t < 90 ? .emotional : .professional }
        if has("orchestra") || has("strings") || has("brass") { return s.range > 14 ? .dramatic : .cinematic }
        if s.tempo == nil { return s.brightness < 900 ? .ambient : .peaceful }
        return t < 66 ? .peaceful : t < 92 ? .cinematic : t < 112 ? .professional : .energetic
    }
}

public extension ReferenceDNA {
    /// Measures up to a minute and a half of a video. Everything happens on this Mac.
    static func analyse(_ file: URL, name: String = "", progress: (@Sendable (Double) -> Void)? = nil) async throws -> ReferenceDNA {
        let info = try await probe(file); guard info.hasVideo else { throw PulsoError("A reference needs a picture. This file has none.") }
        // A long recording is judged by its middle, where the style has settled.
        let long = min(90, info.duration), from = info.duration > 180 ? info.duration * 0.4 : 0
        var out = ReferenceDNA(); out.name = name; out.duration = long; out.width = info.width; out.height = info.height
        let picture = try await aside { try look(file, info, from, long) { progress?($0 * 0.8) } }
        out.background = picture.background; out.colour = picture.colour; out.camera = picture.camera; out.rhythm = picture.rhythm; out.people = picture.people; out.type = picture.type
        if info.hasAudio {
            let wav = FileManager.default.temporaryDirectory.appending(path: "pulso-ref-\(UUID().uuidString).wav"); defer { try? FileManager.default.removeItem(at: wav) }
            try await ffmpeg(["-ss", String(format: "%.3f", from), "-t", String(format: "%.3f", long), "-i", file.path, "-map", "0:a:0", "-ac", "1", "-ar", "22050", wav.path])
            out.sound = try await Ear.measure(wav, changes: out.rhythm.changes)
        }
        progress?(1); return out
    }
    private static func look(_ file: URL, _ info: MediaInfo, _ from: Double, _ long: Double, _ progress: (Double) -> Void) throws -> ReferenceDNA {
        var out = ReferenceDNA(); let w = min(720, info.width), h = info.height * w / max(1, info.width), fps = Look.fps, reader = try FrameReader(file, start: from, duration: long, width: w, height: h, fps: fps)
        var grids: [[Double]] = [], small: [Look.Bitmap] = [], words: [[CGRect]] = [], seen: [Lettering.Seen] = [], subjects: [[String: Double]] = [], faces: [[Face]] = [], held: [(Int, CVPixelBuffer)] = [], pairs: [(Int, Double, Double, Double)] = [], i = 0
        let read = max(4, Int(fps * long / 110)), step = Double(read) / fps // text is read at most about 110 times
        while let b = try reader.next() {
            try Task.checkCancellation()
            try autoreleasepool {
                grids.append(lumaGrid(b, columns: 24, rows: 24))
                if i % read == 0 {
                    let lines = try Lettering.read(b), pic = CIImage(cvPixelBuffer: b)
                    seen.append(.init(time: Double(i) / fps, lines: lines, picture: lines.isEmpty ? nil : pic)); if i % (read * 2) == 0 { small.append(Look.bitmap(pic, pic.extent, width: 48)); words.append(lines.map(\.box)); faces.append(try detectFaces(b)) }
                    if i % (read * 4) == 0 { subjects.append(Look.subjects(b)) }
                }
                if i % 5 == 0 { // the same view half a second later
                    if let (k, a) = held.first, i % 10 == 0 { if let t = Look.travel(a, b) { pairs.append((k, t.zoom / Double(i - k) * fps, t.x / Double(i - k) * fps, t.y / Double(i - k) * fps)) }; held = [] }
                    if held.isEmpty { held = [(i, b)] }
                }
            }
            i += 1; if i % 20 == 0 { progress(min(1, Double(i) / (long * fps))) }
        }
        guard i > 3 else { throw PulsoError("The reference could not be read.") }
        func cells(_ l: [Lettering.Line]) -> Set<Int> { var c = Set<Int>(); for x in l { let q = x.box.insetBy(dx: -0.03, dy: -0.02); for y in max(0, Int(q.minY * 24))...min(23, max(0, Int(q.maxY * 24))) { for z in max(0, Int(q.minX * 24))...min(23, max(0, Int(q.maxX * 24))) { c.insert(y * 24 + z) } } }; return c }
        // Text is read less often than the picture is looked at, so each moment also avoids where words were just before and just after.
        let covered = seen.map { cells($0.lines) }, under = grids.indices.map { k -> Set<Int> in let n = k / read; return [n, n + 1].filter { $0 < covered.count }.reduce(into: Set<Int>()) { $0.formUnion(covered[$1]) } }
        let c = Look.changes(grids, fps: fps, words: under); out.rhythm.cuts = c.cuts; out.rhythm.fades = c.fades; out.rhythm.dips = c.dips
        let marks = [0] + out.rhythm.changes + [Double(i) / fps], lengths = zip(marks, marks.dropFirst()).map { $1 - $0 }; out.rhythm.shot = Double(i) / fps / Double(max(1, lengths.count))
        // Only pairs inside one shot say anything about the camera.
        let marked = out.rhythm.changes
        let calm = pairs.filter { p -> Bool in let t = Double(p.0) / fps; return !marked.contains { $0 > t - 0.6 && $0 < t + 1.6 } }
        out.camera.zoom = Look.middle(calm.map(\.1)); out.camera.across = Look.middle(calm.map(\.2)); out.camera.down = Look.middle(calm.map(\.3))
        out.colour = Look.colour(small, without: words); out.background = Look.background(subjects, colour: out.colour)
        func apart(_ a: [Double], _ b: [Double]) -> Double { var d = 0.0; for (x, y) in zip(a, b) { d += abs(x - y) }; return d / Double(a.count) / 255 }
        out.background.movement = Look.middle(zip(grids, grids.dropFirst()).map { apart($0, $1) })
        let some = faces.compactMap { $0.max { $0.width < $1.width } }; out.people.share = Double(some.count) / Double(max(1, faces.count))
        if !some.isEmpty { out.people.size = Look.middle(some.map(\.height)); out.people.x = Look.middle(some.map(\.midX)); out.people.y = Look.middle(some.map(\.midY)) }
        out.type = Lettering.measure(seen, width: info.width, height: info.height, step: step)
        return out
    }
}
