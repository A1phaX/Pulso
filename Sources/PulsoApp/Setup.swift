import PulsoKit
import SwiftUI

/// What PULSO needs, what is ready, and how big each download is before anyone agrees to it.
struct SetupView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("look") private var look = "dark"
    @State private var checks: [Doctor.Check] = []
    @State private var release: Setup.Release?
    @State private var busy: String?
    @State private var trouble: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { Text("Setup").font(.pulso(26, .heavy)); Spacer(); Button("Done") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.defaultAction) }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if checks.isEmpty { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Checking this Mac").font(.pulso(13)).foregroundStyle(Ink.soft) } }
                    row("Video and sound", "Reads and writes the video files", good("ffmpeg") && good("FFmpeg runs"), missing: "FFmpeg is missing. Copy the line, paste it into Terminal and press Return.") { copy("brew install ffmpeg") }
                    row("Video links", "Fetches a video from a link you paste", good("yt-dlp"), missing: "Needs yt-dlp\(release.map { ", \($0.size / 1_000_000) MB, from its makers on GitHub" } ?? "").") { act("yt-dlp", "Install") { let r = if let release { release } else { try await Setup.latestYtDlp() }; try await Setup.install(r) } }
                    row("YouTube", "Some links need a small helper to open", good("JavaScript runtime"), missing: "Node is missing. Without it many YouTube links do not open.") { copy("brew install node") }
                    row("Speech", "Turns speech into captions on this Mac", good("Speech recognition"), missing: detail("Speech recognition")) { EmptyView() }
                    row("Finding moments", "Apple's language model, on this Mac", good("Language model"), missing: detail("Language model")) { EmptyView() }
                    row("Speaker colours", "Tells voices apart, only if you want it", Voices.isReady && !checks.isEmpty, missing: "A free voice model, \(Voices.size), from Hugging Face.") { act("voices", "Download") { try await Voices.fetch() } }
                    row("Storage", detail("Free storage") + " free. A finished clip takes about 60 MB, and a downloaded hour about 1 to 3 GB.", good("Free storage"), missing: "Less than 10 GB is free. Long videos may not fit.") { EmptyView() }
                    row("Memory", "This Mac has \(ProcessInfo.processInfo.physicalMemory / 1_073_741_824) GB. PULSO itself used at most about 0.8 GB in its tests, and it works on one video at a time.", !checks.isEmpty, missing: "") { EmptyView() }
                }.opacity(checks.isEmpty ? 0.5 : 1)
            }
            if let trouble { Text(trouble).font(.pulso(13)).foregroundStyle(Ink.alert).fixedSize(horizontal: false, vertical: true) }
            HStack { Text("Appearance").font(.pulso(14, .bold)); Picker("Appearance", selection: $look) { Text("Dark").tag("dark"); Text("Light").tag("light"); Text("Like macOS").tag("system") }.pickerStyle(.segmented).labelsHidden().frame(width: 260); Spacer() }
        }
        .padding(28).frame(width: 600, height: 690).background(Ink.room).foregroundStyle(Ink.text)
        .task { await check(); if !good("yt-dlp") { release = try? await Setup.latestYtDlp() } }
    }
    func check() async { checks = await Doctor.run() }
    func good(_ n: String) -> Bool { checks.first { $0.name == n }?.passed == true }
    func detail(_ n: String) -> String { checks.first { $0.name == n }?.detail ?? "" }
    func row<V: View>(_ t: String, _ about: String, _ ok: Bool, missing: String, @ViewBuilder _ v: () -> V) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed").font(.system(size: 17)).foregroundStyle(ok ? Ink.spoken : Ink.soft).accessibilityLabel(ok ? "Ready" : "Not ready")
            VStack(alignment: .leading, spacing: 3) { Text(t).font(.pulso(15, .bold)); Text(ok || checks.isEmpty ? about : missing).font(.pulso(13)).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 8); if !ok, !checks.isEmpty { v() }
        }
    }
    func copy(_ line: String) -> some View { Button("Copy \u{201C}\(line)\u{201D}") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(line, forType: .string) }.buttonStyle(QuietButton()) }
    @ViewBuilder func act(_ id: String, _ name: String, _ f: @escaping () async throws -> Void) -> some View {
        if busy == id { ProgressView().controlSize(.small) } else {
            Button(name) { busy = id; trouble = nil; Task { do { try await f() } catch { trouble = error.localizedDescription }; await check(); busy = nil } }.buttonStyle(QuietButton()).disabled(busy != nil)
        }
    }
}
