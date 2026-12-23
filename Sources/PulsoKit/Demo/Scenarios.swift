import CoreGraphics
import Foundation

/// Short synthetic recordings, one for each kind of video PULSO should understand. All names and events are made up.
public enum Scenario: String, CaseIterable, Sendable {
    case gaming, reaction, competition, podcast, funny, educational

    /// Used as the file name, the way a real recording carries its title.
    public var title: String {
        switch self {
        case .gaming: "Nova plays Canyon Rush"
        case .reaction: "Milo opens viewer mail live"
        case .competition: "Milo vs the Basketball Robot"
        case .podcast: "Second Shift Podcast with Dana Reyes"
        case .funny: "Office Stories with Priya and Tom"
        case .educational: "Kitchen Science with Ada"
        }
    }
    /// Words a truthful title or description should draw on.
    public var essentials: Set<String> {
        switch self {
        case .gaming: ["shortcut", "waterfall", "race", "first", "last", "secret", "canyon", "cave", "won", "wins"]
        case .reaction: ["letter", "teacher", "guitar", "mail", "box", "package", "school"]
        case .competition: ["robot", "basketball", "free", "throws", "shots", "misses", "lost", "loses", "beat", "beats"]
        case .podcast: ["fired", "job", "boss", "company", "quit", "hired", "money", "email"]
        case .funny: ["meeting", "boss", "cat", "microphone", "muted", "mute", "call"]
        case .educational: ["egg", "eggs", "salt", "water", "float", "floats", "sink", "sinks", "fresh"]
        }
    }

    var script: [DemoVideo.Line] {
        func l(_ s: Int, _ t: String, _ m: String? = nil, _ b: String? = nil) -> DemoVideo.Line { .init(speaker: s, text: t, moment: m, banner: b) }
        let before = [l(0, "Hello everyone. Give me a moment, I am just checking the sound and the lights."), l(1, "The sound is fine. The schedule for the week is on the page, same as always."), l(0, "Good. I had soup for lunch. It was a normal soup. Anyway, let me move this chair a little.")]
        let after = [l(0, "Okay, moving on. I need to drink some water and fix the camera."), l(1, "The next stream is on Thursday. The time is on the page."), l(0, "I will also answer some emails later. Nothing else for now.")]
        let m = rawValue, body: [DemoVideo.Line]
        switch self {
        case .gaming: body = [
            l(0, "Okay, last race. I am in eighth place and there is only one lap left. This is terrible.", m, "FINAL LAP"),
            l(0, "Someone in chat told me there is a secret shortcut behind the waterfall. I do not believe it, but I have nothing to lose.", m),
            l(0, "I am turning into the waterfall. Please do not be a wall. Oh my god, it is a cave! There is a whole road in here!", m, "SECRET ROUTE"),
            l(0, "I just passed everybody! I was last and now I am in front! Go, go, go!", m), l(0, "I won! I actually won the race with the waterfall shortcut!", m, "VICTORY")]
        case .reaction: body = [
            l(0, "This box has no name on it, only a note that says, open this one last.", m), l(1, "Go on then. Open it.", m),
            l(0, "It is a guitar. Wait. This is my old guitar. I sold this guitar six years ago to pay my rent!", m), l(1, "No way! Who sent it?", m),
            l(0, "There is a letter. It is from my music teacher. She says, I bought it from the shop the next day, and I kept it until you were ready.", m), l(0, "I cannot believe she kept it for six years. I am going to cry on camera.", m)]
        case .competition: body = [
            l(1, "Here are the rules. Ten free throws each. Milo against the robot. If Milo loses, he washes the robot.", m, "FREE THROWS"),
            l(0, "I played basketball in school. There is no way I lose to a machine.", m), l(1, "Milo has nine out of ten! Now the robot needs a perfect ten to win.", m, "MILO 9"),
            l(0, "It has not missed yet. Why has it not missed yet? This is the last shot.", m, "ROBOT 9"), l(1, "It is in! Ten out of ten! The robot wins!", m, "ROBOT WINS"), l(0, "I just lost to a robot in basketball. Give me the sponge.", m)]
        case .podcast: body = [
            l(0, "Dana, what was the lowest point before you started your company?", m), l(1, "I got fired by email, on my birthday, while I was presenting to a customer.", m), l(0, "During the presentation?", m),
            l(1, "Yes. The email popped up on the big screen. Everybody in the room read it before I did.", m), l(0, "What did you say?", m),
            l(1, "I said, well, it looks like I am available. And the customer hired me on the spot. That customer paid for the first year of my company.", m)]
        case .funny: body = [
            l(0, "Tom, tell them about the meeting with the new boss.", m), l(1, "So I am on a video call with forty people, and I think I am muted. And I start talking to my cat.", m), l(0, "Oh no. What did you say to the cat?", m),
            l(1, "I said, you are the only one in this house who does any real work, you beautiful little manager.", m), l(1, "And then the new boss says, thank you Tom, nobody has ever called me beautiful before.", m), l(0, "He thought you meant him! That is the best thing I have ever heard!", m)]
        case .educational: body = [
            l(0, "How can you tell if an egg is still fresh without breaking it? All you need is a glass of water.", m, "EGG TEST"), l(0, "Put the egg in the water. This one sinks and lies flat on the bottom. That means it is fresh.", m, "FRESH: SINKS"),
            l(0, "Now watch the second egg. It floats! That egg is old, and you should throw it away.", m, "OLD: FLOATS"), l(0, "It works because the shell has tiny holes. Water leaves, air gets in, and the air bubble makes an old egg float.", m)]
        }
        return before + body + after
    }

    /// A simple moving picture of what is being talked about, above the speakers.
    func paint(_ c: CGContext, _ W: Double, _ H: Double, _ t: Double, inside: Double?) {
        func col(_ h: UInt32, _ a: Double = 1) -> CGColor { let x = RGBA(h, a); return CGColor(srgbRed: x.r, green: x.g, blue: x.b, alpha: x.a) }
        func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ k: UInt32) { c.setFillColor(col(k)); c.fillEllipse(in: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)) }
        func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ k: UInt32) { c.setFillColor(col(k)); c.fill(CGRect(x: x, y: y, width: w, height: h)) }
        guard let p = inside else { return }
        switch self {
        case .gaming:
            rect(0, 0, W, H, 0xD98A4B); rect(0, 0, W, H * 0.45, 0x55504A)
            for i in 0..<8 { rect(Double(i) * 200 - (t * 600).truncatingRemainder(dividingBy: 200), H * 0.22, 100, 12, 0xF2F2F2) }
            for i in 0..<5 { oval(Double(i) * 320 + 100 - (t * 160).truncatingRemainder(dividingBy: 320), H * 0.45, 260, 300, 0xA9572C) }
            if p > 0.35 && p < 0.6 { rect(W * 0.55, H * 0.2, 260, H * 0.7, 0x8FD3F4) }
            for (i, k) in [UInt32(0x2C6BE0), 0x2FA84F, 0xE0B12C].enumerated() { let x = W * (0.75 - max(0, p - 0.5) * 1.6) + Double(i) * 90; rect(x, H * 0.3 + Double(i) * 26, 120, 40, k); oval(x + 25, H * 0.3 + Double(i) * 26, 30, 30, 0x111111); oval(x + 95, H * 0.3 + Double(i) * 26, 30, 30, 0x111111) }
            let y = H * 0.12 + sin(t * 9) * 5; rect(W * 0.35, y, 190, 60, 0xE23B4E); rect(W * 0.35 + 45, y + 60, 90, 34, 0xE23B4E); oval(W * 0.35 + 40, y, 46, 46, 0x111111); oval(W * 0.35 + 150, y, 46, 46, 0x111111)
        case .competition:
            rect(0, 0, W, H, 0x2F3B52); rect(0, 0, W, H * 0.25, 0xC98A4B); rect(W * 0.82, H * 0.25, 14, H * 0.5, 0xBBBBBB); rect(W * 0.78, H * 0.66, 90, 120, 0xFFFFFF); rect(W * 0.72, H * 0.66, 80, 8, 0xE2582C)
            let k = (t / 2).truncatingRemainder(dividingBy: 1); oval(W * (0.3 + 0.45 * k), H * (0.45 + 0.9 * k * (1 - k)) + H * 0.22 * k, 54, 54, 0xE2782C)
            rect(W * 0.2, H * 0.25, 90, 150, 0xB9C2CC); rect(W * 0.2 + 15, H * 0.25 + 155, 60, 55, 0xDDE4EA); oval(W * 0.2 + 32, H * 0.25 + 182, 12, 12, 0x20C0FF); oval(W * 0.2 + 60, H * 0.25 + 182, 12, 12, 0x20C0FF)
        case .educational:
            rect(0, 0, W, H, 0xF1E3C8); rect(0, 0, W, H * 0.2, 0x9B6B43)
            for i in 0..<2 { let x = W * (0.3 + 0.32 * Double(i)); rect(x, H * 0.2, 200, 330, 0xCFEAF5); rect(x, H * 0.2, 200, 270, 0x7CC3E3); let on = i == 0 ? p > 0.25 : p > 0.5; if on { oval(x + 100, H * 0.2 + (i == 0 ? 40 : 250 + sin(t * 3) * 6), 110, 80, i == 0 ? 0xF7E7D2 : 0xE3B98C) } }
        default: break
        }
    }
    /// Scenes with a drawn activity cut back to the speaker between turns.
    var drawsActivity: Bool { [.gaming, .competition, .educational].contains(self) }
}
