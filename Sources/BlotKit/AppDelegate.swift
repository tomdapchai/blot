import AppKit
import NoteCore

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowController: MainWindowController?

    public override init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Before any window or view exists, so nothing is built in the wrong
        // appearance and then re-drawn.
        AppDelegate.applyAppearance()

        let store = NoteStore(folderURL: Preferences.shared.notesFolderURL)
        try? store.ensureFolder()

        let controller = MainWindowController(store: store)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        windowController = controller

        NSApp.activate(ignoringOtherApps: true)
    }

    /// Applies the stored appearance. `nil` hands the decision back to the system.
    public static func applyAppearance() {
        switch Preferences.shared.appearance {
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case .system: NSApp.appearance = nil
        }
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    public func applicationWillResignActive(_ notification: Notification) {
        windowController?.flushAll()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        windowController?.saveStateOnQuit()
    }
}
