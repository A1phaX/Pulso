import CryptoKit
import Foundation
import NaturalLanguage
import Translation

/// A clip's captions in another language, timed to the original speech. `from` tells whether they still fit the words they came from.
public struct TranslatedWords: Codable, Hashable, Sendable {
    public var from: String, words: [Word]
    static func mark(_ w: [Word]) -> String { SHA256.hash(data: Data(w.map { "\($0.text)@\(Int($0.start * 10))" }.joined(separator: " ").utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }
}

/// Apple's translator, which works on this Mac. The languages are downloaded by macOS, and only after the person agrees.
public enum CaptionTranslator {
    /// Captions are laid out word by word, and these are written without spaces between words.
    static let withoutSpaces: Set<String> = ["ja", "zh", "th", "lo", "km", "my"]
    public static func languages(from locale: String) async -> [String] {
        let own = Locale.Language(identifier: locale).languageCode?.identifier
        return await LanguageAvailability().supportedLanguages.filter { l in l.languageCode.map { $0.identifier != own && !withoutSpaces.contains($0.identifier) } ?? false }.map(\.minimalIdentifier).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }.sorted { name($0) < name($1) }
    }
    public static func name(_ id: String) -> String { Locale.current.localizedString(forIdentifier: id) ?? id }
    public static func isInstalled(_ to: String, from locale: String) async -> Bool { await LanguageAvailability().status(from: .init(identifier: locale), to: .init(identifier: to)) == .installed }

    /// Whole sentences are translated, because single words lose their meaning. Each new sentence takes the time of the old one.
    public static func translate(_ words: [Word], from locale: String, to: String) async throws -> TranslatedWords {
        guard !words.isEmpty else { return .init(from: TranslatedWords.mark(words), words: []) }
        let a = Locale.Language(identifier: locale), b = Locale.Language(identifier: to)
        switch await LanguageAvailability().status(from: a, to: b) {
        case .installed: break
        case .supported: throw PulsoError("\(name(to)) is not on this Mac yet. Choose it once in PULSO, or add it in System Settings, General, Language & Region, Translation Languages.")
        default: throw PulsoError("macOS cannot translate from \(name(locale)) to \(name(to)).")
        }
        let parts = Transcript(locale: locale, engine: "", words: words).sentences(maxWords: 30), s = TranslationSession(installedSource: a, target: b)
        var out: [Word] = []
        for (i, r) in try await s.translations(from: parts.enumerated().map { .init(sourceText: $1.text, clientIdentifier: "\($0)") }).enumerated() {
            let p = parts[r.clientIdentifier.flatMap(Int.init) ?? i]; out += spread(r.targetText, over: p.words)
        }
        return .init(from: TranslatedWords.mark(words), words: out.sorted { $0.start < $1.start })
    }
    /// Shares the time of the old words among the new ones by length, and keeps the pauses between the old ones free.
    static func spread(_ text: String, over old: [Word]) -> [Word] {
        let new = text.split(whereSeparator: \.isWhitespace).map(String.init); guard !new.isEmpty, !old.isEmpty else { return [] }
        let spoken = old.reduce(0) { $0 + max(0.05, $1.end - $1.start) }, all = Double(new.reduce(0) { $0 + $1.count + 1 })
        /// Where a moment of pure speech lies in the recording.
        func place(_ x: Double) -> Double { var left = x; for w in old { let d = max(0.05, w.end - w.start); if left <= d { return w.start + left }; left -= d }; return old.last!.end }
        var t = 0.0
        return new.map { w in let d = spoken * Double(w.count + 1) / all; defer { t += d }; let a = place(t + 0.001); return Word(w, a, max(a + 0.05, place(t + d))) }
    }
}
