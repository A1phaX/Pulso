import PulsoKit
import SwiftUI

/// Charcoal room, near-black behind it, warm white type, and one light: the yellow PULSO uses for the word being spoken.
enum Ink {
    /// The dark look first, then the light one.
    private static func both(_ d: (Double, Double, Double), _ l: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { a in let c = a.bestMatch(from: [.darkAqua, .aqua]) == .aqua ? l : d; return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1) })
    }
    /// The one light, the same in both looks, and what is written on it.
    static let lamp = Color(red: 1, green: 0.847, blue: 0.302), onLamp = Color(red: 0.063, green: 0.063, blue: 0.071)
    static let room = both((0.063, 0.063, 0.071), (0.957, 0.953, 0.941))
    static let panel = both((0.106, 0.106, 0.118), (0.918, 0.914, 0.898))
    static let raised = both((0.169, 0.169, 0.184), (0.859, 0.855, 0.835))
    static let text = both((0.961, 0.957, 0.949), (0.094, 0.094, 0.106))
    static let soft = both((0.678, 0.678, 0.698), (0.349, 0.345, 0.365))
    static let spoken = both((1, 0.847, 0.302), (0.557, 0.365, 0))
    static let alert = both((1, 0.541, 0.478), (0.69, 0.13, 0.09))
}
extension Font {
    static func pulso(_ size: CGFloat, _ w: Font.Weight = .medium) -> Font { .custom("Avenir Next", size: size).weight(w) }
}
struct MainButton: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.pulso(15, .bold)).foregroundStyle(Ink.onLamp).padding(.horizontal, 22).frame(height: 42)
            .background(Ink.lamp.opacity(enabled ? (c.isPressed ? 0.8 : 1) : 0.35), in: Capsule())
    }
}
struct QuietButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.pulso(13, .semibold)).foregroundStyle(Ink.text).padding(.horizontal, 14).frame(height: 32)
            .background(c.isPressed ? Ink.panel : Ink.raised, in: RoundedRectangle(cornerRadius: 8))
    }
}
func clock(_ s: Double) -> String {
    let t = Int(max(0, s)); return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
}
/// Lays things out like words in a sentence, so nothing leaves a narrow window.
struct Flow: Layout {
    var across: CGFloat = 20, down: CGFloat = 14
    private func rows(_ room: CGFloat, _ s: Subviews) -> [(CGPoint, CGSize)] {
        var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0
        return s.map { v in
            let z = v.sizeThatFits(.unspecified)
            if x > 0, x + z.width > room + 0.5 { x = 0; y += tall + down; tall = 0 }
            defer { x += z.width + across; tall = max(tall, z.height) }
            return (CGPoint(x: x, y: y), z)
        }
    }
    func sizeThatFits(proposal p: ProposedViewSize, subviews s: Subviews, cache: inout ()) -> CGSize {
        let r = rows(p.width ?? .infinity, s); return CGSize(width: min(p.width ?? .infinity, r.map { $0.0.x + $0.1.width }.max() ?? 0), height: r.map { $0.0.y + $0.1.height }.max() ?? 0)
    }
    func placeSubviews(in b: CGRect, proposal p: ProposedViewSize, subviews s: Subviews, cache: inout ()) {
        for (v, r) in zip(s, rows(b.width, s)) { v.place(at: CGPoint(x: b.minX + r.0.x, y: b.minY + r.0.y), proposal: ProposedViewSize(r.1)) }
    }
}
