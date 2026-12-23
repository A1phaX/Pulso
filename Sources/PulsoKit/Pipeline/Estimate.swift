import Foundation

/// How long the steps usually take. The starting figures were measured on an M2 with 8 GB, and every finished video corrects them for this Mac.
public struct Estimate: Codable, Sendable, Equatable {
    /// How much slower or faster this Mac is than the figures below, for each step.
    public var pace: [String: Double] = [:]
    public init() {}
    static let steps: [Progress.Stage] = [.audio, .transcribing, .signals, .watching, .highlights, .titles]
    static func usual(_ s: Progress.Stage, _ long: Double) -> Double {
        switch s {
        case .audio: 2 + long * 0.004
        case .transcribing: 3 + long * 0.013
        case .signals: 1 + long * 0.003
        case .watching: 12 + min(long, 3600) * 0.035
        case .highlights: 200 + min(long, 7200) * 0.03
        case .titles: 55 + min(long, 3600) * 0.012
        default: 0
        }
    }
    public func seconds(_ s: Progress.Stage, video long: Double) -> Double { Self.usual(s, long) * (pace[s.rawValue] ?? 1) }
    /// Time left for a video of this length. A step that is done or was saved earlier costs nothing.
    public func left(video long: Double, done: [Progress.Stage: Double]) -> Double {
        let last = Self.steps.lastIndex { done[$0] != nil } ?? -1
        return Self.steps.enumerated().reduce(0) { sum, x in sum + (x.offset < last ? 0 : seconds(x.element, video: long) * (1 - min(1, max(0, done[x.element] ?? 0)))) }
    }
    /// One slow run must not spoil the figures, so each counts for a third.
    public mutating func learn(_ s: Progress.Stage, video long: Double, took: Double) {
        guard Self.steps.contains(s), long > 0, took > 1 else { return }
        pace[s.rawValue] = min(6, max(0.15, (pace[s.rawValue] ?? 1) * 2 / 3 + took / Self.usual(s, long) / 3))
    }
    public static func words(_ s: Double) -> String { s < 50 ? "Less than a minute left" : s < 100 ? "About a minute left" : s < 3570 ? "About \(Int((s / 60).rounded())) minutes left" : "About \(Int(s / 3600)) h \(Int(s / 60) % 60) min left" }
}
