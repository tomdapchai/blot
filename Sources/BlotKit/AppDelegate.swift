import AppKit
import NoteCore

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowController: MainWindowController?

    public override init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let store = NoteStore(folderURL: Preferences.shared.notesFolderURL)
        try? store.ensureFolder()

        let controller = MainWindowController(store: store)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        windowController = controller

        NSApp.activate(ignoringOtherApps: true)
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    public func applicationWillResignActive(_ notification: Notification) {
        windowController?.flushAll()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        windowController?.saveStateOnQuit()
    }
}
