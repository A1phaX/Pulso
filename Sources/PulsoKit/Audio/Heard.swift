import Foundation

/// Streamers talk to "chat", the people watching. The Mac often writes that down as the name "Chad", and then a clip
/// seems to be about a man who does not exist.
extension Transcript {
    static let chatMark = " · chat"
    /// True when this transcript has been put right already.
    public var chatRead: Bool { engine.hasSuffix(Self.chatMark) }

    /// - known: everything the video says about itself: title, channel and description. A Chad named there is a real one.
    public func readingChat(known: String, live: Bool) -> Transcript {
        guard !chatRead, locale.lowercased().hasPrefix("en"), !Self.plain(known).contains("chad") else { return self }
        let w = words.map { Self.plain($0.text).first ?? "" }, at = w.indices.filter { Self.name(w[$0]) }
        guard !at.isEmpty else { return self }
        // Chat is spoken to, a person called Chad is mostly spoken about.
        let called = at.filter { Self.called(words, $0) }.count, chats = w.indices.filter { w[$0] == "chat" && !(w.indices.contains($0 + 1) && w[$0 + 1] == "gpt") && Self.called(words, $0) }.count
        guard Double(called) >= Double(at.count) * 0.6, live || chats > 0 else { return self }
        var t = self
        for i in at {
            let first = i == 0 || Self.ends(words[i - 1].text)
            t.words[i].text = words[i].text.replacingOccurrences(of: "chad", with: first ? "Chat" : "chat", options: .caseInsensitive)
        }
        t.engine += Self.chatMark; return t
    }
    private static func name(_ w: String) -> Bool { w == "chad" || w == "chad's" }
    private static func plain(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "’", with: "'").split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init) }
    private static func ends(_ s: String) -> Bool { s.last.map { ".!?…".contains($0) } ?? true }
    /// Set apart by punctuation, as someone who is being spoken to: "Chat, look" or "Look, chat!"
    static func called(_ w: [Word], _ i: Int) -> Bool {
        let after = w[i].text.last.map { ",.!?…".contains($0) } ?? false
        let before = i == 0 || w[i - 1].text.last.map { ",.!?…".contains($0) } ?? true
        return after && (before || w[i].text.hasSuffix(","))
    }
}

extension Timeline {
    /// Whether the viewers are spoken to in this stretch. The model otherwise takes "chat" for a person or a conversation.
    func speaksToChat(_ a: Double, _ b: Double) -> Bool {
        sentences.contains { s in s.start < b && s.end > a && s.words.indices.contains { s.words[$0].text.lowercased().hasPrefix("chat") && s.words[$0].text.filter(\.isLetter).count == 4 && Transcript.called(s.words, $0) } }
    }
}

extension CaptionLayout {
    private static let simple: Set<String> = ["yeah", "yes", "yo", "yep", "no", "nah", "nope", "oh", "ah", "uh", "ooh", "whoa", "wow", "woo", "hey", "hi", "hello", "bye", "ok", "okay", "alright", "all", "right", "what", "why", "wait", "go", "come", "on", "let's", "my", "god", "gosh", "shit", "fuck", "damn", "man", "bro", "dude", "guys", "stop", "please", "thank", "thanks", "you", "ha", "haha", "one", "two", "three", "wait", "here", "look"]
    /// A line the recogniser only guessed at. Crowds and music make it write words nobody said, and a wrong caption is worse than none.
    /// Short calls are guessed at as well, but such a guess is mostly right, so they stay.
    public static func isGuess(_ w: [Word]) -> Bool {
        guard !w.isEmpty, w.reduce(0, { $0 + $1.confidence }) / Double(w.count) < 0.22 else { return false }
        return !w.allSatisfy { simple.contains($0.text.lowercased().replacingOccurrences(of: "’", with: "'").filter { $0.isLetter || $0 == "'" }) }
    }
}
