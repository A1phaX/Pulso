import Foundation

/// What sort of recording this is, and what people come to it for. It shapes what is looked for, how it is scored and how it looks.
public struct Genre: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case conversation = "interview or podcast", lesson = "lesson or tutorial", speech = "motivational speech or talk", comedy, sport, news, faith = "religious talk or recitation", performance = "music or stage performance", documentary, review = "product review", other = "something else"
        /// Which of the three ways of choosing clips fits: reactions lead in comedy and sport, words lead elsewhere.
        public var focus: ContentFocus { switch self { case .comedy, .sport, .performance: .streamer; default: .conversation } }
        /// How much more or less each quality counts than usual.
        var emphasis: [KeyPath<Scores, Double>: Double] {
            switch self {
            case .conversation, .other: [:]
            case .lesson: [\Scores.insight: 1.5, \Scores.context: 1.2, \Scores.impact: 0.4, \Scores.surprise: 0.6]
            case .speech: [\Scores.impact: 2, \Scores.payoff: 1.3, \Scores.insight: 0.8]
            case .comedy: [\Scores.emotion: 2, \Scores.payoff: 1.3, \Scores.surprise: 1.4]
            case .sport: [\Scores.clarity: 1.5, \Scores.payoff: 1.3, \Scores.visual: 2, \Scores.surprise: 1.3]
            case .news: [\Scores.context: 1.5, \Scores.clarity: 1.6, \Scores.emotion: 0.5, \Scores.surprise: 0.7]
            case .faith: [\Scores.context: 1.5, \Scores.coherence: 1.4, \Scores.shareability: 0.5, \Scores.surprise: 0.3]
            case .performance: [\Scores.emotion: 1.5, \Scores.audio: 3, \Scores.visual: 2]
            case .documentary: [\Scores.insight: 1.2, \Scores.coherence: 1.3]
            case .review: [\Scores.insight: 1.3, \Scores.payoff: 1.4, \Scores.clarity: 1.3]
            }
        }
        var look: String { switch self {
            case .conversation, .other: ""
            case .lesson: "one complete idea or step with the reason behind it, a common mistake and its fix, or a surprising fact with its explanation. Begin at the question or problem and end when it is solved"
            case .speech: "a story with its lesson, a strong statement together with what backs it, or the build-up and peak of the message"
            case .comedy: "a joke or story with its full set-up and its punchline, and the laughter after it"
            case .sport: "a decisive play from its build-up to its result, a record, a mistake that matters, or a strong reaction with its cause"
            case .news: "one event explained completely: what happened, to whom and why it matters. Never leave out a condition or correction that changes the meaning"
            case .faith: "one complete teaching, story or passage. Never stop inside a quotation, and never leave out the explanation that belongs to it"
            case .performance: "a complete verse, chorus or number, or the moment the audience responds to"
            case .documentary: "one complete finding or story with its evidence"
            case .review: "a verdict together with the test or reason behind it, or a clear comparison"
        } }
        public var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    }
    public var kind = Kind.conversation
    /// In the model's own words, mostly useful for kinds nobody thought of.
    public var about = "", wants = ""
    public init(_ kind: Kind = .conversation, about: String = "", wants: String = "") { self.kind = kind; self.about = about; self.wants = wants }
    /// Added to the recording's title when the model looks for moments.
    var note: String {
        if kind == .conversation { return "" }
        return ". This recording is \(kind == .other ? about : kind.rawValue). Look for \(kind == .other ? wants : kind.look)"
    }
    /// Parts spread over the whole recording, because an introduction often sounds different from the rest.
    static func sample(_ s: [Sentence]) -> String {
        guard s.count > 40 else { return s.map(\.text).joined(separator: " ").prefix(2400).description }
        return (1...5).map { k in let a = s.count * k / 6; return "- " + s[a..<min(s.count, a + 12)].map(\.text).joined(separator: " ").prefix(460) }.joined(separator: "\n")
    }
}
