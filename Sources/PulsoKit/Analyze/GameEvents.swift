import Foundation

/// What a game itself says happened, in its own words on the screen.
public struct GameEvent: Hashable, Sendable {
    public enum Side: Sendable { case good, bad, open }
    public var time: Double
    /// Plain words for titles and reasons, such as "Mission passed".
    public var what: String
    public var side: Side
    /// How much it is worth as the end of a clip, 0 to 1.
    public var weight: Double
    public init(time: Double, what: String, side: Side, weight: Double) { self.time = time; self.what = what; self.side = side; self.weight = weight }
}

public enum Game: String, CaseIterable, Sendable {
    case gta = "Grand Theft Auto", fortnite = "Fortnite", cod = "Call of Duty", valorant = "Valorant", rocket = "Rocket League", minecraft = "Minecraft", souls = "Souls games"
    /// Words in the recording's title that name the game. Whole words only, so "rust" in "trust" is safe.
    var names: [String] { switch self {
        case .gta: ["gta", "gta5", "gta6", "gtav", "gtavi", "grand theft auto"]
        case .fortnite: ["fortnite"]
        case .cod: ["call of duty", "cod", "warzone", "black ops", "modern warfare", "bo6", "bo7", "mw3"]
        case .valorant: ["valorant"]
        case .rocket: ["rocket league"]
        case .minecraft: ["minecraft"]
        case .souls: ["elden ring", "dark souls", "sekiro", "bloodborne", "nightreign"]
    } }
    private typealias Rule = (says: String, what: String, side: GameEvent.Side, weight: Double)
    private var rules: [Rule] { switch self {
        case .gta: [("mission passed", "Mission passed", .good, 0.9), ("heist passed", "Heist passed", .good, 1), ("mission failed", "Mission failed", .bad, 0.8), ("wasted", "Wasted", .bad, 0.8), ("busted", "Busted by the police", .bad, 0.8), ("respect", "Respect earned", .good, 0.4)]
        case .fortnite: [("victory royale", "Victory Royale", .good, 1), ("you placed", "Out of the match", .bad, 0.4), ("eliminated by", "Eliminated", .bad, 0.6), ("you eliminated", "An elimination", .good, 0.5), ("knocked out", "A knockout", .open, 0.4)]
        case .cod: [("final killcam", "The final killcam", .open, 0.7), ("play of the game", "Play of the game", .open, 0.8), ("best play", "Best play", .open, 0.8), ("victory", "Victory", .good, 0.9), ("defeat", "Defeat", .bad, 0.6), ("warzone victory", "Warzone victory", .good, 1), ("squad eliminated", "Squad eliminated", .open, 0.6), ("nuke", "A nuke", .good, 0.9)]
        case .valorant: [("ace", "An ace", .good, 1), ("clutch", "A clutch", .good, 0.95), ("flawless", "A flawless round", .good, 0.7), ("spike defused", "Spike defused", .open, 0.7), ("spike detonated", "Spike detonated", .open, 0.6), ("victory", "Victory", .good, 0.8), ("defeat", "Defeat", .bad, 0.6)]
        case .rocket: [("epic save", "An epic save", .good, 0.8), ("hat trick", "A hat trick", .good, 0.9), ("goal", "A goal", .open, 0.7), ("overtime", "Overtime", .open, 0.4), ("winner", "The match is won", .open, 0.7)]
        case .minecraft: [("you died", "Died", .bad, 0.8), ("game over", "Game over", .bad, 0.9), ("was slain by", "Slain", .bad, 0.6), ("fell from a high place", "Fell from a high place", .bad, 0.7), ("tried to swim in lava", "Swam in lava", .bad, 0.8), ("blew up", "Blown up", .bad, 0.7)]
        case .souls: [("you died", "Died", .bad, 0.7), ("enemy felled", "Enemy felled", .good, 0.9), ("great enemy felled", "Great enemy felled", .good, 1), ("victory achieved", "Victory achieved", .good, 1), ("prey slaughtered", "Prey slaughtered", .good, 1)]
    } }

    /// The game a title names. The screen alone is not trusted for this: a chat message can say "wasted" too.
    public static func named(in title: String, chapters: [String] = []) -> Game? {
        for t in [title] + chapters { let w = " " + Timeline.words(t).joined(separator: " ") + " "; if let g = allCases.first(where: { $0.names.contains { w.contains(" \($0) ") } }) { return g } }
        return nil
    }

    /// Events in order of time. One message stays up for seconds and is read many times, so it counts once in fifteen.
    public func events(_ texts: [ScreenText]) -> [GameEvent] {
        var out: [GameEvent] = []
        // Longer wording first, so "great enemy felled" is not taken for "enemy felled".
        let rules = rules.sorted { $0.says.count > $1.says.count }
        for t in texts.sorted(by: { $0.start < $1.start }) {
            let w = Timeline.words(t.text); guard !w.isEmpty else { continue }
            let line = " " + w.joined(separator: " ") + " "
            for r in rules {
                let n = r.says.split(separator: " ").count
                // One word counts when it stands almost alone and large. Two or more say it by themselves.
                guard line.contains(" \(r.says) "), n > 1 || (w.count <= 2 && t.size >= 0.045) else { continue }
                if !out.contains(where: { $0.what == r.what && t.start - $0.time < 15 }) { out.append(GameEvent(time: t.start, what: r.what, side: r.side, weight: r.weight)) }
                break
            }
        }
        return out
    }
}

public extension Timeline {
    var game: Game? { Game.named(in: recording, chapters: chapters.map(\.title)) }
    func gameEvents(_ a: Double = 0, _ b: Double = .infinity) -> [GameEvent] { game?.events(sight.texts.filter { $0.start < b && $0.end > a }) ?? [] }
}
