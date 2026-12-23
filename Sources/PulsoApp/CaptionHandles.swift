import AppKit
import PulsoKit
import SwiftUI

/// The frame around the subtitles in the preview. Drag it anywhere, pull a corner to change the size, pull a side to change the width.
struct CaptionHandles: View {
    enum Grip { case move, corner, side }
    @Environment(AppModel.self) var model
    let player: PreviewPlayer
    @State private var over = false
    @State private var from: (style: CaptionStyle, box: CGRect)?
    @State private var now: CaptionStyle?
    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: 1 / 15, paused: !player.playing)) { _ in
                let _ = player.revision
                if let b = player.captionBox {
                    let r = CGRect(x: b.minX * g.size.width, y: b.minY * g.size.height, width: b.width * g.size.width, height: b.height * g.size.height), on = over || from != nil
                    ZStack {
                        Rectangle().fill(.white.opacity(0.001)).overlay { Rectangle().stroke(Ink.spoken, lineWidth: 1.5).opacity(on ? 1 : 0) }
                            .frame(width: r.width, height: r.height).contentShape(Rectangle()).position(x: r.midX, y: r.midY)
                            .gesture(drag(.move, g.size)).onTapGesture { player.toggle() }
                            .accessibilityElement().accessibilityLabel("Subtitles, drag to move")
                        ForEach(0..<2, id: \.self) { i in grip(.side, g.size, CGPoint(x: i == 0 ? r.minX : r.maxX, y: r.midY), on) }
                        ForEach(0..<4, id: \.self) { i in grip(.corner, g.size, CGPoint(x: i % 2 == 0 ? r.minX : r.maxX, y: i < 2 ? r.minY : r.maxY), on) }
                    }.onHover { over = $0 }
                }
            }
        }.coordinateSpace(.named("picture"))
    }
    func grip(_ k: Grip, _ s: CGSize, _ p: CGPoint, _ on: Bool) -> some View {
        RoundedRectangle(cornerRadius: k == .side ? 3 : 5).fill(Ink.spoken).frame(width: k == .side ? 6 : 10, height: k == .side ? 18 : 10).opacity(on ? 1 : 0)
            .frame(width: 22, height: 22).contentShape(Rectangle()).position(p).gesture(drag(k, s))
            .accessibilityLabel(k == .side ? "Subtitle width" : "Subtitle size")
    }
    func drag(_ k: Grip, _ s: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("picture")).onChanged { d in
            guard s.width > 1, let b = from?.box ?? player.captionBox else { return }
            if from == nil { from = (model.session.settings.style, b) }
            guard let start = from?.style else { return }
            var n = start; let cx = start.x ?? b.midX, cy = start.x == nil ? b.midY : start.position
            n.x = cx; n.position = cy
            switch k {
            case .move: n.x = min(1, max(0, cx + d.translation.width / s.width)); n.position = min(1, max(0, cy + d.translation.height / s.height))
            case .corner:
                // How far the pointer is from the middle, compared with where it began.
                let mid = CGPoint(x: b.midX * s.width, y: b.midY * s.height), a = hypot(d.startLocation.x - mid.x, d.startLocation.y - mid.y), z = hypot(d.location.x - mid.x, d.location.y - mid.y)
                let scale = z / max(8, a); n.size = min(240, max(20, start.size * scale)); if let w = start.width { n.width = min(0.97, max(0.15, w * scale)) }
            case .side: n.width = min(0.97, max(0.15, abs(d.location.x / s.width - b.midX) * 2))
            }
            now = n; var all = model.session.settings; all.style = n; player.restyle(all)
        }.onEnded { _ in if let now { model.styleCaptions(now) }; from = nil; now = nil }
    }
}

/// Saves one clip on its own.
struct DownloadButton: View {
    @Environment(AppModel.self) var model
    let clip: Candidate
    var body: some View {
        Group {
            if model.making == clip.id { ProgressView(value: model.exporting?.fraction ?? 0).progressViewStyle(.circular).controlSize(.small).accessibilityLabel("Making \(clip.title)") }
            else if model.waiting.contains(clip.id) { Button { model.waiting.removeAll { $0 == clip.id } } label: { Image(systemName: "clock") }.help("Waiting its turn. Click to take it back.").accessibilityLabel("Waiting") }
            else { Button { model.download(clip) } label: { Image(systemName: "arrow.down.circle") }.help("Download only this clip").accessibilityLabel("Download \(clip.title)") }
            if let u = model.saved[clip.id], model.making != clip.id { Button { NSWorkspace.shared.activateFileViewerSelecting([u]) } label: { Image(systemName: "folder") }.help("Show the finished video in Finder").accessibilityLabel("Show \(clip.title) in Finder") }
        }.buttonStyle(.plain).font(.system(size: 17)).foregroundStyle(Ink.soft).frame(minWidth: 20)
    }
}

extension AppModel {
    func styleCaptions(_ s: CaptionStyle) { session.settings.style = s; session.settings.automaticLook = false; saveSettings() }
    func placeCaptions(_ x: Double, _ y: Double) { var s = session.settings.style; s.x = x; s.position = y; styleCaptions(s) }
    func unplaceCaptions() {
        var s = session.settings.style, d = CaptionStyle.preset(s.name) ?? CaptionStyle(name: s.name)
        d.x = nil; s.x = nil; s.width = nil; s.position = d.position; s.size = d.size; styleCaptions(s)
    }
    func tick(_ all: Bool) { kept = all ? Set(clips.map(\.id)) : []; saveEdits() }
}
