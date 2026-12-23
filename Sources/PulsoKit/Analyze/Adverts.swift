import Foundation

/// A part of a recording that sells something, or asks for likes, instead of carrying the programme on.
public struct Advert: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case sponsor, plea }
    public var start: Double, end: Double
    public var kind: Kind
    /// False when the signs are thin. Such a part is never used for a clip on its own account, and the person is told about it.
    public var sure: Bool
    /// What gave it away, in the words that were said or shown.
    public var signs: [String]
    public init(start: Double, end: Double, kind: Kind = .sponsor, sure: Bool = true, signs: [String] = []) { self.start = start; self.end = end; self.kind = kind; self.sure = sure; self.signs = signs }
    public var range: ClosedRange<Double> { start...max(start, end) }
}

/// Finds adverts read out inside a programme. A brand being mentioned is not a sign: people talk about companies all the time.
/// The signs are the things only a promotion says or shows, and several of them close together.
enum Adverts {
    /// Said by hardly anyone outside an advert.
    private static let plain: [(String, Double)] = [
        (#"\b(our|my|today'?s|this (episode|video|podcast|show)'?s|the show'?s) (new |main |lead |headline )?(sponsor|sponsors)\b"#, 3),
        (#"\bsponsor(s|ed|ing)? (the|this|our|my|today'?s) (show|podcast|episode|video|channel|programme|program)\b"#, 3), (#"\b(sponsored|brought to you|made possible|supported) by\b"#, 2.5), (#"\b(who|which) (is|are) (also )?(a |our |my )?(proud )?(sponsor|sponsors|partner|partners) (of|on)\b"#, 3),
        (#"\buse (my |our |the )?(promo |discount |special |offer )?code\b"#, 3), (#"\b(promo|discount|coupon|offer|referral) code\b"#, 3), (#"\bwith (my |the )?code [a-z]+ ?\d*\b"#, 2),
        (#"(\b\d+|\bpercent|%) ?(%|percent)? off\b.{0,40}\b(first|1st|next|your|order|month|purchase|subscription|plan|today|site ?wide)\b"#, 3), (#"\b(first|1st) (order|purchase|box|month|3 months|year|shipment)\b.{0,30}\b(free|off|%|for)\b"#, 2), (#"\b\d+ ?% off\b"#, 2),
        (#"\bterms (and|&) conditions( apply)?\b"#, 2.5), (#"\b(free|no[- ]obligation) (trial|shipping|delivery|gift|consultation|sample)\b"#, 2), (#"\bmoney[- ]back guarantee\b"#, 2.5), (#"\bcancel (at )?any ?time\b"#, 1.5),
        (#"\b[a-z0-9-]+(\.| dot )(com|ai|co|io|net|org|app|shop|store|health|uk)( ?/ ?| slash | forward slash )[a-z]+"#, 3), (#"\b(head|go|heading|going) (over )?to [a-z0-9 -]{0,24}(\.| dot )(com|ai|co|io|net|org|app|shop|store|gg)\b"#, 2.5), (#"\bvisit [a-z0-9 -]{0,24}(\.| dot )(com|ai|co|io|net|org|app|shop|store)\b"#, 2.5),
        (#"\b(one of my|my own) (companies|brands|products) (has|have|is|just|called)\b"#, 2), (#"\bi('ve| have)? invested in (this|the|that) (company|brand|business)\b"#, 2), (#"\bi'?m an? (proud )?(investor|ambassador|brand ambassador|shareholder) (in|of|for)\b"#, 2),
        (#"\b(now )?available (now )?(at|in) (waitrose|tesco|target|walmart|costco|whole foods|holland|boots|amazon|all good)\b"#, 2), (#"\bgrab (your|yours|their|one|some|a) .{0,60}\b(at|from|today|now)\b"#, 1.5), (#"\b(sign up|get started|download it|try it|order|shop) (today|now|for free)\b"#, 1.5),
        (#"\b(link|links|offer|details) (is |are )?(in|to) (the|my) (description|bio|show notes)\b"#, 1.5), (#"\b(click|tap|hit) (the|that|on the) link\b"#, 1.5), (#"\bspecial offer\b"#, 1.5), (#"\bexclusive (deal|offer|discount)\b"#, 2),
    ]
    /// Asking for likes and subscriptions. It is no advert, and still nobody wants a clip of it.
    private static let pleas: [(String, Double)] = [
        (#"\b(hit|press|smash|click|tap) (the|that) (subscribe|like|follow|bell)\b"#, 2.5), (#"\bsubscribe (to|button|if|and|now|wherever|below)\b"#, 1.5), (#"\b(don'?t|haven'?t|not|yet to) (yet )?(forget to )?subscribed?\b"#, 1.5), (#"\bsmall favou?r\b"#, 1), (#"\b(like|follow|share) and subscribe\b"#, 2.5), (#"\bfollow (the|this|our) (show|channel|podcast)\b"#, 2), (#"\bpercent(age)? of (you|people) (that |who )?.{0,30}(listen|watch|subscribe)"#, 1.5), (#"\bleave (us )?a (review|rating|comment)\b"#, 1.5),
    ]
    /// Written on the picture by a promotion.
    private static let shown: [(String, Double)] = [(#"\b[a-z0-9-]+\.(com|ai|co|io|net|org|app|shop|store)i? ?/ ?[a-z]"#, 2.5), (#"\buse code\b"#, 3), (#"\bcode:? ?[a-z]+\d+\b"#, 2.5), (#"\b\d+ ?% off\b"#, 2.5), (#"\bterms (and|&) conditions\b"#, 2), (#"\bt&cs? apply\b"#, 2), (#"\b(free trial|first (order|month))\b"#, 1.5), (#"\bpaid (partnership|promotion)\b"#, 3), (#"\bsponsored\b"#, 2.5)]

    struct Sign { var at: Double, end: Double, weight: Double, words: String, plea: Bool, seen: Bool }
    private static func hits(_ t: String, _ list: [(String, Double)]) -> (Double, String)? {
        var best: (Double, String)?, sum = 0.0
        for (p, w) in list { if let r = t.range(of: p, options: .regularExpression) { sum += w; if best == nil || w > best!.0 { best = (w, String(t[r])) } } }
        return best.map { (min(4.5, sum), $0.1) }
    }
    static func signs(_ s: [Sentence], _ screen: [ScreenText]) -> [Sign] {
        func even(_ t: String) -> String { t.lowercased().replacingOccurrences(of: "\u{2019}", with: "'") }
        var out: [Sign] = []
        for (i, x) in s.enumerated() {
            let t = even(x.text)
            if let h = hits(t, plain) { out.append(Sign(at: x.start, end: x.end, weight: h.0, words: h.1, plea: false, seen: false)) }
            // An address said with a pause in it is split over two sentences.
            else if i + 1 < s.count, s[i + 1].start - x.end < 1.2, hits(even(s[i + 1].text), plain) == nil, let h = hits(t + " " + even(s[i + 1].text), plain) { out.append(Sign(at: x.start, end: s[i + 1].end, weight: h.0, words: h.1, plea: false, seen: false)) }
            if let h = hits(t, pleas) { out.append(Sign(at: x.start, end: x.end, weight: h.0, words: h.1, plea: true, seen: false)) }
        }
        for x in screen { if let h = hits(even(x.text), shown) { out.append(Sign(at: x.start, end: x.end, weight: h.0, words: x.text.trimmingCharacters(in: .whitespaces), plea: false, seen: true)) } }
        return out.sorted { $0.at < $1.at }
    }

    /// Ways back into the programme after a break.
    static func resumes(_ t: String) -> Bool {
        let l = Highlighter.plain(t)
        return ["we were talking", "you were saying", "as you were saying", "back to", "so going back", "where were we", "i was really thinking", "i was thinking", "you said", "you mentioned", "going back to", "let's get back", "now back to", "and now"].contains { l.hasPrefix($0) } || l.hasSuffix("?") || t.contains("?")
    }

    /// The adverts in a recording. `voices` tells who says each sentence, where that is known: an advert is one person speaking
    /// without being interrupted, which shows where it begins better than any words do.
    static func find(_ s: [Sentence], screen: [ScreenText] = [], duration: Double, promotes: (@Sendable (String) async throws -> Bool)? = nil) async throws -> [Advert] {
        guard !s.isEmpty else { return [] }
        let all = signs(s, screen)
        // Signs that belong together are at most a minute or so apart.
        var groups: [[Sign]] = []
        for x in all { if let l = groups.last, l[0].plea == x.plea || x.seen, x.at - l.map(\.end).max()! < 75 { groups[groups.count - 1].append(x) } else { groups.append([x]) } }
        var out: [Advert] = []
        for g in groups {
            // The same words read twice, or a line that stays on screen, count once.
            var once: [String: Double] = [:]; for x in g { let k = x.words.lowercased(); once[k] = max(once[k] ?? 0, x.weight) }
            let weight = once.values.reduce(0, +), spoken = g.filter { !$0.seen }
            guard weight >= 1.5, let lead = spoken.first ?? g.first else { continue }
            let from = g.map(\.at).min()!, to = g.filter { !$0.seen }.map(\.end).max() ?? g.map(\.end).max()!
            guard let i = s.lastIndex(where: { $0.start <= max(lead.at, from) + 0.1 }), let j = s.lastIndex(where: { $0.start < to - 0.05 }) else { continue }
            var a = i, b = max(i, j), sure = weight >= 3
            // One lone line of a guest naming their own website, in the middle of an answer, is conversation.
            func text(_ r: ClosedRange<Int>) -> String { s[r].map(\.text).joined(separator: " ") }
            let voice = Set(s[i].words.compactMap(\.voice)).count == 1 ? s[i].words.first?.voice : s[i].words.compactMap(\.voice).max()
            func same(_ k: Int) -> Bool { guard let voice else { return true }; let v = s[k].words.compactMap(\.voice); return v.isEmpty || v.filter { $0 == voice }.count * 2 >= v.count }
            func chatter(_ k: Int) -> Bool { s[k].words.count <= 4 }
            let known = s[i].words.contains { $0.voice != nil }, reach = known ? 130.0 : 75
            while a > 0, s[i].start - s[a - 1].start < reach, s[a].start - s[a - 1].end < 3.5 {
                let k = a - 1
                if !same(k), s[k].words.count >= 2 { break }
                if chatter(k), k == 0 || chatter(k - 1) || !same(k - 1) { break }
                if g[0].plea, s[k].text.contains("?") { break }
                a = k
            }
            // Without voices the words have to show where the promotion starts, so ever longer pieces are read.
            if !known, let promotes, a < i {
                var k = i
                while k > a { let n = max(a, k - 3); if try await promotes(text(n...(k - 1))) { k = n } else { break } }
                a = k
            }
            // The programme goes on right after the last sign, give or take a closing line.
            var extra = 0
            while b + 1 < s.count, extra < 2, s[b + 1].start - s[b].end < 1.5, s[b + 1].words.count <= 9, same(b + 1), !resumes(s[b + 1].text) { b += 1; extra += 1 }
            // A plea for subscribers is one speech, up to the next question or the next person.
            if g[0].plea { while b + 1 < s.count, s[b + 1].end - s[a].start < 60, s[b + 1].start - s[b].end < 1.5, same(b + 1), !s[b + 1].text.contains("?") { b += 1 } }
            let end = max(s[b].end, g.filter(\.seen).map { min($0.end, s[b].end + 4) }.max() ?? 0)
            if !sure || g[0].plea == false && s[b].end - s[a].start < 8 {
                if let promotes { let ad = try await promotes(text(a...b)); if !ad, weight < 3 { continue }; if ad, weight >= 2.5 { sure = true } }
                else if weight < 2 { continue }
            }
            out.append(Advert(start: s[a].start, end: end, kind: g[0].plea ? .plea : .sponsor, sure: sure, signs: Array(NSOrderedSet(array: g.sorted { $0.weight > $1.weight }.map(\.words)).array.prefix(4)) as? [String] ?? []))
        }
        // One break may hold several adverts, back to back.
        var joined: [Advert] = []
        for x in out.sorted(by: { $0.start < $1.start }) {
            if var l = joined.last, x.start - l.end < 12 { l.end = max(l.end, x.end); l.sure = l.sure || x.sure; l.signs = Array((l.signs + x.signs).prefix(6)); if x.kind == .sponsor { l.kind = .sponsor }; joined[joined.count - 1] = l } else { joined.append(x) }
        }
        return joined
    }
}
