import AVFoundation
import Foundation
import Speech

public protocol Transcriber: Sendable {
    var name: String { get }
    func transcribe(_ audio: URL, locale: String, progress: (@Sendable (Double) -> Void)?) async throws -> Transcript
}

/// macOS's built-in on-device speech recognition.
public struct AppleTranscriber: Transcriber {
    public let name = "apple-speech"
    public init() {}

    public static func supportedLocales() async -> [String] { await SpeechTranscriber.supportedLocales.map(\.identifier).sorted() }

    /// The language to transcribe a linked video in: what the site says it is, unless the person chose another.
    /// Captions in the wrong language are useless, so an unsupported one is an error, not a guess.
    public static func locale(for language: String?, chosen: String) async throws -> String {
        guard let l = language?.split(separator: "-").first.map({ String($0).lowercased() }), !chosen.lowercased().hasPrefix(l) else { return chosen }
        if let s = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language!)) { return s.identifier }
        throw PulsoError("This video is in \(Locale(identifier: "en").localizedString(forLanguageCode: l) ?? l), which this Mac cannot transcribe yet, so the captions would be wrong." + (l == "ar" ? " For a recitation, choose \u{201C}Quran recitation\u{201D} as the kind of video. It needs no transcription." : ""))
    }

    public func transcribe(_ audio: URL, locale: String, progress: (@Sendable (Double) -> Void)? = nil) async throws -> Transcript {
        guard SpeechTranscriber.isAvailable else { throw PulsoError("On-device speech recognition is not available on this Mac.") }
        guard let loc = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: locale)) else {
            throw PulsoError("On-device speech recognition does not support \(locale).")
        }
        let t = SpeechTranscriber(locale: loc, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange, .transcriptionConfidence])
        // Languages are small system assets that macOS fetches once and shares between apps.
        if let r = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await r.downloadAndInstall() }
        let file = try AVAudioFile(forReading: audio)
        let total = Double(file.length) / file.fileFormat.sampleRate
        guard total > 0.1 else { throw PulsoError("The audio track is empty.") }
        let analyzer = SpeechAnalyzer(modules: [t])
        let collect = Task { () throws -> [Word] in
            var words: [Word] = []
            for try await r in t.results {
                for run in r.text.runs {
                    guard let range = run.audioTimeRange else { continue }
                    Self.append(String(r.text[run.range].characters), range.start.seconds, range.end.seconds, run.transcriptionConfidence ?? 0.5, to: &words)
                }
                progress?(min(1, r.range.end.seconds / total))
            }
            return words
        }
        return try await withTaskCancellationHandler {
            do {
                if let last = try await analyzer.analyzeSequence(from: file) { try await analyzer.finalizeAndFinish(through: last) }
                else { await analyzer.cancelAndFinishNow() }
                let words = try await collect.value
                try Task.checkCancellation()
                return Transcript(locale: loc.identifier, engine: name, words: words.map(\.readable))
            } catch { collect.cancel(); throw error }
        } onCancel: { Task { await analyzer.cancelAndFinishNow() } }
    }

    /// One recognised run can hold several words, or only punctuation.
    static func append(_ text: String, _ a: Double, _ b: Double, _ conf: Double, to words: inout [Word]) {
        let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !parts.isEmpty else { return }
        if parts.count == 1, parts[0].rangeOfCharacter(from: .alphanumerics) == nil, !words.isEmpty { words[words.count - 1].text += parts[0]; return }
        let total = Double(parts.reduce(0) { $0 + $1.count })
        var at = a
        for p in parts { let d = (b - a) * Double(p.count) / total; words.append(Word(p, at, at + d, confidence: conf)); at += d }
    }
}
