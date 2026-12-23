import AVFoundation
import PulsoKit
import SwiftUI

/// Finished videos side by side, playing together. The one with the light has the sound.
struct CompareView: View {
    @Environment(AppModel.self) var model
    @Environment(\.dismiss) private var dismiss
    let videos: [ExportedClip], versions: Bool
    @State private var players: [AVPlayer] = []
    @State private var heard = 0
    @State private var playing = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { Text(versions ? "Four edits of the same moment" : "Finished videos").font(.pulso(24, .heavy)); Spacer(); Button("Close") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction) }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 18) {
                    ForEach(Array(videos.enumerated()), id: \.offset) { i, v in
                        VStack(alignment: .leading, spacing: 9) {
                            Group { if i < players.count { FinishedVideo(player: players[i]) } else { Color.black } }
                                .aspectRatio(shape(v), contentMode: .fit).frame(height: versions ? 330 : 360).clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay { RoundedRectangle(cornerRadius: 10).stroke(i == heard ? Ink.spoken : .clear, lineWidth: 2.5) }
                                .onTapGesture { hear(i) }.accessibilityAddTraits(.isButton).accessibilityLabel("Hear \(name(v))")
                            Text(name(v)).font(.pulso(15, .bold)).lineLimit(2).frame(maxWidth: 203, alignment: .leading)
                            if versions, let x = Variation.named(name(v)) { Text(x.about).font(.pulso(12)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 203, minHeight: 50, alignment: .topLeading)
                                Button("Use this edit") { model.use(x); dismiss() }.buttonStyle(QuietButton()) }
                            let bad = v.quality.checks.filter { !$0.passed }
                            Text(bad.isEmpty ? "All checks passed" : bad.map { "\($0.name): \($0.detail)" }.joined(separator: "\n")).font(.pulso(12)).foregroundStyle(bad.isEmpty ? Ink.soft : Ink.alert).frame(maxWidth: 203, alignment: .leading)
                        }
                    }
                }
            }
            HStack(spacing: 12) {
                Button(playing ? "Pause" : versions ? "Play together" : "Play") { playing ? pause() : play() }.buttonStyle(MainButton()).keyboardShortcut(.space, modifiers: [])
                Button("From the start") { players.forEach { $0.seek(to: .zero) }; play() }.buttonStyle(QuietButton())
                Text("Click a video to hear it.").font(.pulso(13)).foregroundStyle(Ink.soft)
            }
        }
        .padding(28).frame(minWidth: 1020, minHeight: 700).background(Ink.room).foregroundStyle(Ink.text)
        .onAppear { players = videos.map { AVPlayer(url: $0.video) }; hear(0) }.onDisappear { pause() }
    }
    func name(_ v: ExportedClip) -> String { versions ? v.video.deletingLastPathComponent().lastPathComponent : v.candidate.title }
    func shape(_ v: ExportedClip) -> CGFloat { let s = model.session.settings.size; return CGFloat(s.width) / CGFloat(s.height) }
    func hear(_ i: Int) { heard = i; for (k, p) in players.enumerated() { p.isMuted = k != i }; if playing, !versions { play() } }
    func play() { playing = true; for (k, p) in players.enumerated() where versions || k == heard { p.play() }; if !versions { for (k, p) in players.enumerated() where k != heard { p.pause() } } }
    func pause() { playing = false; players.forEach { $0.pause() } }
}

private struct FinishedVideo: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> NSView { let v = NSView(); let l = AVPlayerLayer(player: player); l.videoGravity = .resizeAspect; v.layer = l; v.wantsLayer = true; return v }
    func updateNSView(_ v: NSView, context: Context) { (v.layer as? AVPlayerLayer)?.player = player }
}
