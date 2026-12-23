import AVFoundation
import Foundation
import SoundAnalysis

public struct SoundEvent: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case laughter, applause, cheering, gasp, shout, music, crying, booing, action = "game action" }
    /// Sounds people make in response to something. Gunfire and engines are loud, but they are not a reaction.
    public static let human: Set<Kind> = [.laughter, .applause, .cheering, .gasp, .shout, .crying, .booing]
    public var kind: Kind
    public var start: Double, end: Double
    public var confidence: Double
    public init(kind: Kind, start: Double, end: Double, confidence: Double) { self.kind = kind; self.start = start; self.end = end; self.confidence = confidence }
}

public struct Signals: Codable, Sendable {
    public static let step = 0.1
    /// Loudness in dBFS for each 0.1 s.
    public var loudness: [Float]
    public var events: [SoundEvent]
    /// Typical speech level and spread, which make "loud" relative to this recording.
    public var median = 0.0, spread = 1.0
    public var noiseFloor = -60.0

    public init(loudness: [Float], events: [SoundEvent]) {
        self.loudness = loudness; self.events = events
        let sorted = loudness.sorted()
        guard !sorted.isEmpty else { return }
        func q(_ p: Double) -> Double { Double(sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))]) }
        noiseFloor = q(0.05)
        let voiced = sorted.filter { Double($0) > max(-50, q(0.5) - 20) }
        if !voiced.isEmpty { median = Double(voiced[voiced.count / 2]); spread = max(2, Double(voiced[Int(Double(voiced.count) * 0.9)]) - median) }
    }
    public func levels(_ a: Double, _ b: Double) -> ArraySlice<Float> {
        let i = max(0, min(loudness.count, Int(a / Self.step))), j = max(i, min(loudness.count, Int((b / Self.step).rounded(.up))))
        return loudness[i..<j]
    }
    /// How far the loudest half second rises above normal speech, in spreads.
    public func peak(_ a: Double, _ b: Double) -> Double {
        let s = levels(a, b).sorted(by: >).prefix(5)
        return s.isEmpty ? 0 : (s.reduce(0) { $0 + Double($1) } / Double(s.count) - median) / spread
    }
    public func events(_ a: Double, _ b: Double) -> [SoundEvent] { events.filter { $0.end > a && $0.start < b } }
}

public func analyzeSignals(_ wav: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws -> Signals {
    async let loud = aside { try measureLoudness(wav) }
    async let events = detectSounds(wav, progress: progress)
    return try await Signals(loudness: loud, events: events)
}

func measureLoudness(_ wav: URL) throws -> [Float] {
    let f = try AVAudioFile(forReading: wav), n = AVAudioFrameCount(f.fileFormat.sampleRate * Signals.step)
    let chunk = n * 600
    guard let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: chunk) else { return [] }
    var out: [Float] = []
    while f.framePosition < f.length {
        try Task.checkCancellation()
        try f.read(into: buf, frameCount: chunk)
        guard buf.frameLength > 0, let d = buf.floatChannelData?[0] else { break }
        for s in stride(from: 0, to: Int(buf.frameLength), by: Int(n)) {
            let e = min(Int(buf.frameLength), s + Int(n)); var sum: Float = 0
            for i in s..<e { sum += d[i] * d[i] }
            out.append(max(-90, 10 * log10(sum / Float(e - s) + 1e-10)))
        }
    }
    return out
}

private final class SoundObserver: NSObject, SNResultsObserving, @unchecked Sendable {
    static let map: [String: (SoundEvent.Kind, Double)] = [
        "laughter": (.laughter, 0.5), "belly_laugh": (.laughter, 0.5), "giggling": (.laughter, 0.5), "chuckle_chortle": (.laughter, 0.5), "snicker": (.laughter, 0.6),
        "applause": (.applause, 0.6), "clapping": (.applause, 0.7), "cheering": (.cheering, 0.5), "crowd": (.cheering, 0.75),
        "gasp": (.gasp, 0.5), "screaming": (.shout, 0.5), "shout": (.shout, 0.5), "yell": (.shout, 0.5), "battle_cry": (.shout, 0.6), "music": (.music, 0.8), "crying_sobbing": (.crying, 0.6), "booing": (.booing, 0.6),
        "gunshot_gunfire": (.action, 0.6), "artillery_fire": (.action, 0.6), "explosion": (.action, 0.6), "boom": (.action, 0.7), "race_car": (.action, 0.6), "engine_accelerating_revving": (.action, 0.6), "tire_squeal": (.action, 0.6), "glass_breaking": (.action, 0.6),
    ]
    var events: [SoundEvent] = [], failure: Error?
    let total: Double, progress: (@Sendable (Double) -> Void)?
    init(total: Double, progress: (@Sendable (Double) -> Void)?) { self.total = total; self.progress = progress }
    func request(_ r: SNRequest, didProduce result: SNResult) {
        guard let c = result as? SNClassificationResult else { return }
        let a = c.timeRange.start.seconds, b = c.timeRange.end.seconds
        for x in c.classifications.prefix(6) {
            guard let (kind, threshold) = Self.map[x.identifier], x.confidence >= threshold else { continue }
            if let i = events.lastIndex(where: { $0.kind == kind }), a - events[i].end < 0.3 {
                events[i].end = max(events[i].end, b); events[i].confidence = max(events[i].confidence, x.confidence)
            } else { events.append(SoundEvent(kind: kind, start: a, end: b, confidence: x.confidence)) }
        }
        progress?(min(1, b / total))
    }
    func request(_ r: SNRequest, didFailWithError e: Error) { failure = e }
}

func detectSounds(_ wav: URL, progress: (@Sendable (Double) -> Void)?) async throws -> [SoundEvent] {
    let f = try AVAudioFile(forReading: wav)
    let analyzer = try SNAudioFileAnalyzer(url: wav), req = try SNClassifySoundRequest(classifierIdentifier: .version1)
    req.windowDuration = CMTime(seconds: 1, preferredTimescale: 16000); req.overlapFactor = 0.25
    let obs = SoundObserver(total: Double(f.length) / f.fileFormat.sampleRate, progress: progress)
    try analyzer.add(req, withObserver: obs)
    await withTaskCancellationHandler { _ = await analyzer.analyze() } onCancel: { analyzer.cancelAnalysis() }
    try Task.checkCancellation()
    if let e = obs.failure { throw e }
    return obs.events.sorted { $0.start < $1.start }
}
