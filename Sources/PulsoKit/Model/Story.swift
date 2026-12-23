import Foundation

/// A thread told in pictures: the post first, then one card for each answer or each part of the story.
/// Only what was pasted is shown. A missing name, time or count stays away and is never made up.
public struct PostStory: Codable, Hashable, Sendable {
    public struct Card: Codable, Hashable, Sendable, Identifiable {
        public var id = UUID()
        public var author: String?, age: String?, text: String
        public init(author: String? = nil, age: String? = nil, text: String) { self.author = author; self.age = age; self.text = text }
    }
    public enum Kind: String, Codable, CaseIterable, Sendable { case answers = "Question and answers", tale = "One long story" }
    public var kind = Kind.answers
    public var community: String?, author: String?, age: String?
    public var title = "", votes: String?, comments: String?, adult = false
    public var cards: [Card] = []
    public init() {}

    static let furniture: Set<String> = ["upvote", "downvote", "reply", "share", "award", "save", "report", "follow", "more replies", "view more comments", "go to comments", "sort by:", "best", "top", "op", "join", "read more", "edited", "comments section", "give award", "level 1", "level 2", "continue this thread", "promoted", "add a comment", "search comments", "expand comment search", "·", "•", "vote", "locked post.", "archived post.", "profile badge for the achievement top 1% commenter", "top 1% commenter", "top 1% poster", "track me", "hide", "single comment thread", "see full discussion", "open", "u/deleted", "stickied comment", "moderator announcement", "mod"]
    private static func matches(_ s: String, _ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
    /// "18h", "18 hr. ago", "2 days ago", "3mo ago".
    static func age(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " •·\t")).lowercased()
        if t == "just now" || t == "now" { return "now" }
        guard matches(t, #"^\d+\s*(s|m|h|d|w|mo|y|yr|yrs|sec|min|mins|hr|hrs|hour|hours|minute|minutes|day|days|week|weeks|month|months|year|years)\.?(\s+ago)?$"#) else { return nil }
        let n = t.prefix { $0.isNumber }, u = t.dropFirst(n.count).trimmingCharacters(in: .whitespaces)
        return n + (u.hasPrefix("mo") ? "mo" : u.hasPrefix("y") ? "y" : String(u.first!))
    }
    static func isCount(_ s: String) -> Bool { matches(s, #"^\d[\d.,]*\s?[km]?$"#) }
    static func isName(_ s: String) -> Bool { matches(s, #"^(u/)?[A-Za-z0-9_-]{2,24}$"#) }
    private static func bare(_ s: String) -> String { s.lowercased().hasPrefix("u/") ? String(s.dropFirst(2)) : s }

    /// Reads a thread copied from its page, or plain text: the first line, then one block for each answer.
    public static func read(_ raw: String, _ kind: Kind = .answers) -> PostStory {
        var s = PostStory(); s.kind = kind
        var lines = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{00A0}", with: " ").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        // Someone's line: "u/name", "name • 18h", or a name with its age within the next lines.
        func writer(_ i: Int) -> (String, String?, Int)? {
            let l = lines[i]
            let parts = l.components(separatedBy: CharacterSet(charactersIn: "•·")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if parts.count >= 2, isName(parts[0]), let a = parts.dropFirst().compactMap({ age($0) }).first { return (bare(parts[0]), a, i + 1) }
            if parts.count == 1, isName(parts[0]) {
                var j = i + 1, marks = 0
                while j < lines.count, marks < 5 {
                    if let a = age(lines[j]) { return (bare(parts[0]), a, j + 1) }
                    let k = lines[j].lowercased(); guard k.isEmpty || furniture.contains(k) || k == "•" else { break }
                    j += 1; marks += 1
                }
                if parts[0].lowercased().hasPrefix("u/") { return (bare(parts[0]), nil, i + 1) }
            }
            return nil
        }
        lines = lines.filter { !matches($0, #"^(u/)?[A-Za-z0-9_-]+ avatar$|^r/\w+ icon$|^avatar$|^\[?image\]?$|^\d+ more repl(y|ies)$|^edited .* ago$"#) }
        var i = 0, now: Card?, headed = false, body: [Card] = [], opening: [String] = []
        func close() { if var c = now { c.text = tidy(c.text); if !c.text.isEmpty { body.append(c) } }; now = nil }
        while i < lines.count {
            let l = lines[i], low = l.lowercased()
            if s.community == nil, !headed, let r = l.range(of: #"^r/\w{2,21}"#, options: .regularExpression) {
                s.community = String(l[r]); let rest = String(l[r.upperBound...])
                for p in rest.components(separatedBy: CharacterSet(charactersIn: "•·")) { let p = p.trimmingCharacters(in: .whitespaces); if let a = age(p) { s.age = a } else if p.lowercased().hasPrefix("u/"), isName(p) { s.author = bare(p) } }
                i += 1; continue
            }
            if low == "nsfw" { s.adult = true; i += 1; continue }
            if let (n, a, next) = writer(i) {
                if s.title.isEmpty, opening.isEmpty, s.author == nil { s.author = n; s.age = a ?? s.age } else { close(); headed = true; now = Card(author: n, age: a, text: "") }
                i = next; continue
            }
            if s.title.isEmpty, let a = age(l) { s.age = a; i += 1; continue }
            // The community page puts the author alone on a line under the age.
            if s.title.isEmpty, s.community != nil, s.author == nil, isName(l), !furniture.contains(low), i + 1 < lines.count { s.author = bare(l); i += 1; continue }
            if low == "upvote" || low == "downvote" || low == "go to comments" {
                var j = i + 1; while j < lines.count, lines[j].isEmpty { j += 1 }
                if j < lines.count, isCount(lines[j]) { if !headed, !s.title.isEmpty { if low == "upvote" { s.votes = lines[j] } else { s.comments = lines[j] } }; i = j + 1 } else { i += 1 }
                continue
            }
            if furniture.contains(low) { i += 1; continue }
            if s.title.isEmpty { if !l.isEmpty { s.title = l }; i += 1; continue }
            if now != nil { now!.text += l + "\n" } else { opening.append(l) }
            i += 1
        }
        close()
        // Text under the title belongs to the story, or holds the answers when nobody is named.
        let blocks = opening.joined(separator: "\n").components(separatedBy: "\n\n").map(tidy).filter { !$0.isEmpty }
        switch kind {
        case .answers: s.cards = (headed ? (blocks.isEmpty ? [] : [Card(author: s.author, age: s.age, text: blocks.joined(separator: "\n\n"))]) : blocks.map { Card(text: $0) }) + body
        case .tale: s.cards = ([blocks.joined(separator: "\n\n")].filter { !$0.isEmpty }.map { Card(author: s.author, age: s.age, text: $0) }) + body
        }
        return s
    }
    static func tidy(_ t: String) -> String { t.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Words for the post itself.
    public var caption: String { ([title, "#redditstories #reddit" + (community.map { " #" + $0.dropFirst(2).lowercased() } ?? "")]).filter { !$0.isEmpty }.joined(separator: "\n") }
}
