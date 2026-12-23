import AppKit

/// Closing the window leaves PULSO working, as in other Mac apps, and a click in the Dock brings it back.
/// Quitting in the middle of work asks first.
@MainActor final class Staying: NSObject, NSApplicationDelegate {
    static weak var model: AppModel?
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        guard let what = Self.model?.unfinished else { return .terminateNow }
        // Shutting down the Mac must not hang on a question nobody sees.
        if NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil { return .terminateNow }
        let a = NSAlert(); a.messageText = "PULSO is still \(what)."
        a.informativeText = "If you quit now, the finished steps are kept, and the work goes on from there when you open the project again."
        a.addButton(withTitle: "Keep working"); a.addButton(withTitle: "Quit")
        return a.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}
