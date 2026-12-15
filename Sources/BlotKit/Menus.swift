import AppKit

public enum Menus {
    public static func install(target: MainWindowController) {
        let mainMenu = NSMenu()

        // App menu
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Blot", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Preferences…", action: #selector(MainWindowController.showPreferences(_:)), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Blot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        // File
        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New Note", action: #selector(MainWindowController.newTab), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "Open…", action: #selector(MainWindowController.openDocument(_:)), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Save", action: #selector(MainWindowController.saveCurrentTab(_:)), keyEquivalent: "s")
        fileMenu.addItem(withTitle: "Save As…", action: #selector(MainWindowController.saveCurrentTabAs(_:)), keyEquivalent: "S")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Tab", action: #selector(MainWindowController.closeCurrentTab), keyEquivalent: "w")
        fileMenu.addItem(withTitle: "Reopen Closed Tab", action: #selector(MainWindowController.reopenClosedTab(_:)), keyEquivalent: "T")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Move Note to Trash", action: #selector(MainWindowController.moveToTrash), keyEquivalent: "\u{8}")
        fileMenu.addItem(withTitle: "Reveal in Finder", action: #selector(MainWindowController.revealCurrentNote(_:)), keyEquivalent: "r")
        fileItem.submenu = fileMenu

        // Edit
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Find…", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f").tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        editMenu.addItem(withTitle: "Find Next", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "g").tag = Int(NSFindPanelAction.next.rawValue)
        editMenu.addItem(withTitle: "Find Previous", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "G").tag = Int(NSFindPanelAction.previous.rawValue)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Indent", action: #selector(EditorTextView.indentSelection(_:)), keyEquivalent: "]")
        editMenu.addItem(withTitle: "Outdent", action: #selector(EditorTextView.outdentSelection(_:)), keyEquivalent: "[")
        editItem.submenu = editMenu

        // View
        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Zoom In", action: #selector(MainWindowController.zoomIn(_:)), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Zoom Out", action: #selector(MainWindowController.zoomOut(_:)), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "Actual Size", action: #selector(MainWindowController.actualSize(_:)), keyEquivalent: "0")
        viewMenu.addItem(.separator())
        let wrapItem = NSMenuItem(
            title: "Word Wrap",
            action: #selector(MainWindowController.toggleWordWrap(_:)),
            keyEquivalent: ""
        )
        wrapItem.state = Preferences.shared.wordWrap ? .on : .off
        viewMenu.addItem(wrapItem)
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Larger Image", action: #selector(MainWindowController.growImage(_:)), keyEquivalent: String(UnicodeScalar(NSDownArrowFunctionKey)!))
        viewMenu.addItem(withTitle: "Smaller Image", action: #selector(MainWindowController.shrinkImage(_:)), keyEquivalent: String(UnicodeScalar(NSUpArrowFunctionKey)!))
        viewMenu.addItem(.separator())
        for (title, value) in [("Light", "light"), ("Dark", "dark"), ("System", "system")] {
            let item = NSMenuItem(title: title, action: #selector(MainWindowController.setAppearance(_:)), keyEquivalent: "")
            item.representedObject = value
            viewMenu.addItem(item)
        }
        viewItem.submenu = viewMenu

        // Window
        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Next Tab", action: #selector(MainWindowController.nextTab), keyEquivalent: String(UnicodeScalar(NSRightArrowFunctionKey)!))
        windowMenu.addItem(withTitle: "Previous Tab", action: #selector(MainWindowController.previousTab), keyEquivalent: String(UnicodeScalar(NSLeftArrowFunctionKey)!))
        for index in 1...9 {
            windowMenu.addItem(
                withTitle: "Tab \(index)",
                action: #selector(MainWindowController.selectTabByNumber(_:)),
                keyEquivalent: "\(index)"
            ).tag = index
        }
        windowItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu

        // ⌘⌫ and ⌥⌘←/→ keyboard equivalents
        fileMenu.item(withTitle: "Move Note to Trash")?.keyEquivalentModifierMask = [.command]
        windowMenu.item(withTitle: "Next Tab")?.keyEquivalentModifierMask = [.command, .option]
        windowMenu.item(withTitle: "Previous Tab")?.keyEquivalentModifierMask = [.command, .option]
        for index in 1...9 {
            windowMenu.item(withTitle: "Tab \(index)")?.keyEquivalentModifierMask = [.command]
        }
        viewMenu.item(withTitle: "Larger Image")?.keyEquivalentModifierMask = [.command, .option]
        viewMenu.item(withTitle: "Smaller Image")?.keyEquivalentModifierMask = [.command, .option]

        NSApp.mainMenu = mainMenu
    }
}
