import Foundation

public struct Word: Codable, Hashable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double
    public var confidence: Double
    /// The person's own line break after this word: true for one here, false for none. Nil lets the layout decide.
    public var cut: Bool?
    /// Who says it, 0 for the main speaker. Only set while captions show it.
    var voice: Int?
    public init(_ text: String, _ start: Double, _ end: Double, confidence: Double = 1) {
        self.text = text; self.start = start; self.end = end; self.confidence = confidence
    }
    /// Lowercased, punctuation-free form used for comparisons.
    public var bare: String { text.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted) }
    /// Long numbers as people read them: "$100000000000" becomes "$100 billion". Anything not round stays exactly as it was.
    var readable: Word {
        // The recogniser now and then puts a stray sign in front of a word, such as "+and".
        if let f = text.first, "+*~|_=".contains(f), text.dropFirst().first?.isLetter == true { var w = self; w.text = String(text.drop { "+*~|_=".contains($0) }); return w.readable }
        if let r = text.range(of: #"[.,](?=[!?]$)"#, options: .regularExpression), !text.hasSuffix("...!"), !text.hasSuffix("...?") { var w = self; w.text.removeSubrange(r); return w.readable }
        guard let r = text.range(of: "[0-9]{7,15}", options: .regularExpression), !text.contains(","), let n = Int(text[r]) else { return self }
        let after = text[r.upperBound...]; guard !(after.first.map { $0.isNumber || ($0 == "." && after.dropFirst().first?.isNumber == true) } ?? false) else { return self }
        for (size, name) in [(1_000_000_000_000, "trillion"), (1_000_000_000, "billion"), (1_000_000, "million")] where n >= size {
            guard n % (size / 10) == 0 else { return self }
            var w = self
            if after.hasPrefix("s"), n == size { w.text = text[..<r.lowerBound] + name + after } else { w.text = text[..<r.lowerBound] + (n % size == 0 ? "\(n / size)" : "\(n / size).\(n % size / (size / 10))") + " " + name + after }
            return w
        }
        return self
    }
    var endsSentence: Bool {
        guard let c = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'”’)")).last else { return false }
        return ".?!…。？！".contains(c)
    }
    var endsClause: Bool { endsSentence || (text.last.map { ",;:—".contains($0) } ?? false) }
}

public struct Sentence: Codable, Hashable, Sendable {
    public var words: [Word]
    public init(words: [Word]) { self.words = words }
    public var start: Double { words.first?.start ?? 0 }
    public var end: Double { words.last?.end ?? 0 }
    public var text: String { words.map(\.text).joined(separator: " ") }
    /// False when the speaker was cut off by a pause rather than finishing.
    public var isComplete: Bool { words.last?.endsSentence ?? false }
    /// Whether the recogniser was sure enough of these words to build anything on them. Crowds and music make it write words nobody said.
    public var isClear: Bool { words.isEmpty || words.reduce(0) { $0 + $1.confidence } / Double(words.count) >= 0.42 }
}

public struct Transcript: Codable, Sendable {
    public var locale: String
    public var engine: String
    public var words: [Word]
    public init(locale: String, engine: String, words: [Word]) { self.locale = locale; self.engine = engine; self.words = words }

    public func words(from a: Double, to b: Double) -> [Word] {
        words.filter { ($0.start + $0.end) / 2 >= a && ($0.start + $0.end) / 2 < b }
    }

    /// Splits on sentence punctuation, on long pauses, and at a hard word limit so that
    /// unpunctuated speech never becomes one enormous sentence.
    public func sentences(pause: Double = 1.0, maxWords: Int = 45) -> [Sentence] {
        var out: [Sentence] = [], cur: [Word] = []
        for (i, w) in words.enumerated() {
            cur.append(w)
            let gap = i + 1 < words.count ? words[i + 1].start - w.end : .infinity
            if w.endsSentence || gap > pause || cur.count >= maxWords {
                out.append(Sentence(words: cur)); cur = []
            }
        }
        return out
    }
}
