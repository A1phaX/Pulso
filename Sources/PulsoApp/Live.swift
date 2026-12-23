import PulsoKit
import SwiftUI

/// The stream being clipped, as shown on the first screen.
struct LiveCard { var title: String, folder: URL, state = Live.State(), stopping = false, finished = false }

extension AppModel {
    func goLive(_ v: RemoteVideo, _ s: Session) {
        guard streaming == nil else { problem = "One stream at a time. Stop \u{201C}\(stream?.title ?? "")\u{201D} first."; return }
        let folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Movies/PULSO/\(Pipeline.safeName(v.title))"), home = store.home.appending(path: "downloads"), store = store
        do { recording = try RemoteSource.tape(v, to: home) } catch { problem = error.localizedDescription; return }
        stream = LiveCard(title: v.title, folder: folder); let r = recording!
        let quit = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in r.stop() }
        streaming = Task {
            defer { NotificationCenter.default.removeObserver(quit); streaming = nil; recording = nil; reload() }
            do {
                let end = try await Live().run(r, title: v.title, origin: v, store: store, preferences: s.preferences, settings: s.settings, locale: s.locale, to: folder,
                    turn: { [weak self] in try await self?.waitTurn(); return { [weak self] in Task { @MainActor in self?.leaveTurn() } } },
                    tell: { [weak self] st in Task { @MainActor in self?.stream?.state = st } })
                stream?.state = end; stream?.finished = true
                if end.recorded < 1 { stream = nil; problem = RemoteSource.whyEmpty(r, v.link).localizedDescription }
            } catch is CancellationError { stream = nil } catch { stream?.finished = true; stream?.state.trouble = error.localizedDescription }
        }
    }
    func stopLive() { stream?.stopping = true; recording?.stop() }
}

struct LiveView: View {
    @Environment(AppModel.self) var model
    var card: LiveCard
    var body: some View {
        let s = card.state
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) { if !s.ended, !card.finished { Circle().fill(Ink.alert).frame(width: 8, height: 8).accessibilityHidden(true) }; Text(card.finished ? "Stream finished" : s.ended ? "Finishing the last part" : card.stopping ? "Stopping" : s.lost ? "Connecting again" : "Recording live").font(.pulso(15, .bold)) }
            Text(card.title).font(.pulso(13, .semibold)).lineLimit(2)
            Text("\(clock(s.recorded)) recorded" + (s.working.map { ". Working on \(clock($0.lowerBound)) to \(clock($0.upperBound)): \(s.step.lowercased())" } ?? (s.clips.isEmpty && !card.finished ? ". The first clips come after about 10 minutes" : ""))).font(.pulso(12)).foregroundStyle(Ink.soft).monospacedDigit().fixedSize(horizontal: false, vertical: true)
            Text(s.clips.isEmpty ? "No clips yet" : "\(s.clips.count) \(s.clips.count == 1 ? "clip" : "clips") ready").font(.pulso(13, .bold))
            if let t = s.trouble { Text(t).font(.pulso(12)).foregroundStyle(Ink.alert).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                if !s.clips.isEmpty { Button("Open folder") { NSWorkspace.shared.open(card.folder) }.buttonStyle(QuietButton()) }
                if card.finished { Button("Close") { model.stream = nil }.buttonStyle(QuietButton()) } else if !card.stopping, !s.ended { Button("Stop recording") { model.stopLive() }.buttonStyle(QuietButton()).help("What was recorded is still clipped") }
            }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Ink.room, in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 12).padding(.bottom, 18)
    }
}
