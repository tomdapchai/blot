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

        Menus.install(target: controller)

        NSApp.activate(ignoringOtherApps: true)

        // A direct launch of the binary (as `uicheck.sh` does, so the throwaway
        // support directory in the environment applies) never receives the
        // LaunchServices open event, so the note path arrives as a plain
        // argument instead. Finder's hand-over is handled below. An argument
        // starting with "-" is a defaults override, not a path, however it ends.
        if let notePath = CommandLine.arguments
            .dropFirst()
            .first(where: { !$0.hasPrefix("-") && $0.hasSuffix(".note") }) {
            controller.openNote(at: URL(fileURLWithPath: notePath))
        }
    }

    public func application(_ application: NSApplication, open urls: [URL]) {
        guard let controller = windowController else { return }
        for url in urls {
            controller.openNote(at: url)
        }
    }

    /// The appearance named by the preference. `nil` hands the decision back
    /// to the system.
    public static func storedAppearance() -> NSAppearance? {
        switch Preferences.shared.appearance {
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        case .system: return nil
        }
    }

    /// Applies the stored appearance to the app's windows.
    ///
    /// Deliberately sets each window's `appearance` rather than
    /// `NSApp.appearance`: on macOS 26 changing the global appearance while a
    /// scroll view with overlay scrollers exists makes AppKit's appearance
    /// backstop walk into an NSMenuItem and abort with an unrecognized
    /// selector. Per-window appearance gives the same result and never
    /// touches the broken app-level backstop.
    public static func applyAppearance() {
        guard let delegate = NSApp.delegate as? AppDelegate else { return }
        let appearance = storedAppearance()
        // Only our own two windows: NSApp.windows can include transient menu
        // windows while a popup is closing, and walking those is what triggers
        // AppKit's NSMenuItem appearance-backstop crash on macOS 26.
        delegate.windowController?.window?.appearance = appearance
        delegate.windowController?.preferencesController?.window?.appearance = appearance
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let controller = windowController else { return .terminateNow }
        guard controller.flushAllOrReportFailure() else {
            let alert = NSAlert()
            alert.messageText = "Some notes could not be saved."
            alert.informativeText = "If you quit now, the changes that could not be written will be lost."
            alert.window.appearance = AppDelegate.storedAppearance()
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Quit Anyway")
            return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
        }
        return .terminateNow
    }

    public func applicationWillResignActive(_ notification: Notification) {
        windowController?.flushAll()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        windowController?.saveStateOnQuit()
    }
}
