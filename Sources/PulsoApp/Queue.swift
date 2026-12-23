import AppKit
import PulsoKit
import SwiftUI

/// Lets one heavy job run at a time, in the order they were asked for. Two at once would not fit in 8 GB.
@MainActor final class Gate {
    private(set) var busy = false; private var line: [(UUID, CheckedContinuation<Bool, Never>)] = []
    func enter() async throws {
        if !busy { busy = true; return }
        let id = UUID()
        let mine = await withTaskCancellationHandler { await withCheckedContinuation { c in if Task.isCancelled { c.resume(returning: false) } else { line.append((id, c)) } } } onCancel: { Task { @MainActor in self.leave(id) } }
        if !mine { throw CancellationError() }
    }
    private func leave(_ id: UUID) { if let i = line.firstIndex(where: { $0.0 == id }) { line.remove(at: i).1.resume(returning: false) } }
    func exit() { if line.isEmpty { busy = false } else { line.removeFirst().1.resume(returning: true) } }
}

/// Videos waiting to be turned into finished clips. The list is on disk, so it is still there after a restart.
@MainActor @Observable final class WorkQueue {
    struct Item: Codable, Identifiable { enum State: String, Codable { case waiting, working, done, failed }
        var id: UUID, name: String, link: String, file: URL?, session: Session, state: State, note: String, folder: URL?
        init(name: String, link: String, file: URL?, session: Session) { id = UUID(); self.name = name; self.link = link; self.file = file; self.session = session; state = .waiting; note = ""; folder = nil }
    }
    private(set) var items: [Item] = []
    private(set) var step = ""
    private(set) var fraction = 0.0
    private var runner: Task<Void, Never>?
    @ObservationIgnored var run: ((Item, @escaping @Sendable (String, Double) -> Void) async throws -> (URL, String))?
    private let file: URL
    init(_ home: URL) {
        file = home.appending(path: "queue.json")
        items = (try? JSONDecoder().decode([Item].self, from: Data(contentsOf: file))) ?? []
        for i in items.indices where items[i].state == .working { items[i].state = .waiting } // PULSO was closed during it; finished steps are kept
    }
    private func save() { try? JSONEncoder().encode(items).write(to: file, options: .atomic) }
    func add(_ i: Item) { items.append(i); save(); go() }
    func remove(_ id: UUID) { if items.first(where: { $0.id == id })?.state == .working { runner?.cancel(); runner = nil }; items.removeAll { $0.id == id }; save(); go() }
    /// A link is shown by its video's title as soon as that is known.
    func rename(_ id: UUID, _ name: String) { if let i = items.firstIndex(where: { $0.id == id }), !name.isEmpty { items[i].name = name; save() } }
    func again(_ id: UUID) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].state = .waiting; items[i].note = ""; save(); go() } }
    var unfinished: Bool { items.contains { $0.state == .waiting || $0.state == .working } }
    func go() {
        guard runner == nil, let run, items.contains(where: { $0.state == .waiting }) else { return }
        runner = Task { [weak self] in
            while let self, let i = self.items.firstIndex(where: { $0.state == .waiting }), !Task.isCancelled {
                let item = self.items[i]; self.items[i].state = .working; self.step = "Waiting for the current job"; self.fraction = 0; self.save()
                var end = item
                do { let r = try await run(item) { s, f in Task { @MainActor in self.step = s; self.fraction = f } }; end.state = .done; end.folder = r.0; end.note = r.1 }
                catch is CancellationError { return } catch { end.state = .failed; end.note = error.localizedDescription }
                if let k = self.items.firstIndex(where: { $0.id == item.id }) { end.name = self.items[k].name; self.items[k] = end }
                self.save(); NSApp.requestUserAttention(.informationalRequest)
            }
            if !Task.isCancelled { self?.runner = nil }
        }
    }
}

struct QueueList: View {
    @Environment(AppModel.self) var model
    var body: some View {
        let q = model.queue
        VStack(alignment: .leading, spacing: 10) {
            Text("Queue").font(.pulso(15, .bold))
            ForEach(q.items) { i in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top) {
                        Text(i.name).font(.pulso(13, .semibold)).lineLimit(1).truncationMode(.middle); Spacer()
                        Button { q.remove(i.id) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }.buttonStyle(.plain).foregroundStyle(Ink.soft).accessibilityLabel(i.state == .working ? "Stop \(i.name)" : "Remove \(i.name)")
                    }
                    switch i.state {
                    case .waiting: Text("Waiting").font(.pulso(12)).foregroundStyle(Ink.soft)
                    case .working: Text(q.step).font(.pulso(12)).foregroundStyle(Ink.soft).lineLimit(1); ProgressView(value: min(1, q.fraction)).controlSize(.small)
                    case .done: HStack { Text(i.note).font(.pulso(12)).foregroundStyle(Ink.soft).lineLimit(2); Spacer(); if let f = i.folder { Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([f]) }.buttonStyle(.plain).font(.pulso(12, .bold)).foregroundStyle(Ink.spoken) } }
                    case .failed: Text(i.note).font(.pulso(12)).foregroundStyle(Ink.alert).lineLimit(3); Button("Try again") { q.again(i.id) }.buttonStyle(.plain).font(.pulso(12, .bold)).foregroundStyle(Ink.spoken)
                    }
                }
            }
        }.padding(.horizontal, 12)
    }
}
