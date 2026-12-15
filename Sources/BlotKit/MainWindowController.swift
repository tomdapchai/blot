import AppKit
import NoteCore
import UniformTypeIdentifiers

public final class MainWindowController: NSWindowController, NSWindowDelegate, TabStripViewDelegate {
    let store: NoteStore
    private let session = Session()
    var tabs: [TabController] = []
    var currentIndex = 0
    var closedTabURLs: [URL] = []
    var preferencesController: PreferencesWindowController?

    fileprivate let tabStrip = TabStripView()
    private let container = AppearanceReportingView()
    private let statusBar = StatusBarView()
    private let banner = BannerView()
    private var bannerHeight: NSLayoutConstraint!

    public init(store: NoteStore) {
        self.store = store
        let harness = ProcessInfo.processInfo.environment["BLOT_SUPPORT_DIR"] != nil
        let frame = NSRect(x: 0, y: 0, width: 960, height: 640)
        let mask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let window: NSWindow = harness
            ? CaptureWindow(contentRect: frame, styleMask: mask, backing: .buffered, defer: false)
            : BlotWindow(contentRect: frame, styleMask: mask, backing: .buffered, defer: false)
        window.animationBehavior = .none
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Blot"
        // A capture run (uicheck.sh sets BLOT_SUPPORT_DIR) uses a fixed frame:
        // the demo note has to fit in one capture, and the user's saved window
        // size must neither leak into that capture nor be overwritten by it.
        // The height comes from the harness because it is a property of the
        // demo note; a note taller than the display is why capture runs get a
        // `CaptureWindow`, which AppKit is not allowed to shrink to the screen.
        if !harness {
            window.setFrameAutosaveName("BlotMainWindow")
        } else {
            let height = Double(ProcessInfo.processInfo.environment["BLOT_WINDOW_HEIGHT"] ?? "") ?? 880
            window.setContentSize(NSSize(width: 960, height: height))
        }
        super.init(window: window)
        window.appearance = AppDelegate.storedAppearance()
        window.delegate = self
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(preferencesDidChange(_:)),
            name: Preferences.didChangeNotification,
            object: nil
        )
        applyWindowChrome()
        buildChrome()
        restoreSession()
    }

    public required init?(coder: NSCoder) { nil }

    @objc private func preferencesDidChange(_ notification: Notification) {
        for tab in tabs {
            tab.applyPreferences()
        }
        refreshWordWrapMenuState()
    }

    @objc public func toggleWordWrap(_ sender: Any?) {
        Preferences.shared.wordWrap.toggle()
    }

    private func refreshWordWrapMenuState() {
        let item = NSApp.mainMenu?
            .item(withTitle: "View")?.submenu?
            .item(withTitle: "Word Wrap")
        item?.state = Preferences.shared.wordWrap ? .on : .off
    }

    /// The titlebar is transparent, so what shows behind the traffic lights is the
    /// window's own background. Painted with the strip's bar colour, the traffic
    /// lights sit on the same grey bar as the tabs instead of beside it.
    private func applyWindowChrome() {
        guard let window else { return }
        window.backgroundColor = TabStripView.barColor(for: window.effectiveAppearance)
        window.titlebarAppearsTransparent = true
    }

    private func buildChrome() {
        guard let window, let content = window.contentView else { return }

        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = tabStrip
        // `.left` anchors the strip immediately after the traffic lights. With
        // `.right` the strip was right-aligned into the middle of the titlebar,
        // which is where the gap before the first tab came from.
        accessory.layoutAttribute = .left
        tabStrip.delegate = self
        window.addTitlebarAccessoryViewController(accessory)
        sizeTabStrip()

        container.translatesAutoresizingMaskIntoConstraints = false
        container.onAppearanceChange = { [weak self] in self?.applyWindowChrome() }
        content.addSubview(container)

        statusBar.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(statusBar)
        banner.translatesAutoresizingMaskIntoConstraints = false
        banner.isHidden = true
        banner.onHide = { [weak self] in self?.bannerHeight.constant = 0 }
        content.addSubview(banner)

        bannerHeight = banner.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            container.topAnchor.constraint(equalTo: banner.bottomAnchor),
            container.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 22),
            banner.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            banner.topAnchor.constraint(equalTo: content.topAnchor),
            bannerHeight,
        ])
    }

    // MARK: - Session

    /// The titlebar places the strip after the traffic lights but never resizes
    /// it, so its width is recomputed from the window instead of hard-coded:
    /// the tabs then lay themselves out from the strip's x = 0, next to the
    /// lights, at every window size.
    private func sizeTabStrip() {
        guard let window else { return }
        let left = tabStrip.convert(NSPoint.zero, to: nil).x
        tabStrip.frame = NSRect(
            x: tabStrip.frame.minX,
            y: 0,
            width: max(0, window.frame.width - left),
            height: Theme.tabStripHeight
        )
        tabStrip.needsDisplay = true
    }

    /// Gives the window the active tab's own undo manager, so Undo/Redo
    /// (which AppKit routes through the window) only ever touch the current
    /// tab and never actions left behind by a closed or renamed tab.
    public func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        currentTab?.textView.customUndoManager
    }

    public func windowDidResize(_ notification: Notification) {
        sizeTabStrip()
        for tab in tabs {
            tab.dismissCompletion()
        }
    }

    public func windowDidMove(_ notification: Notification) {
        for tab in tabs {
            tab.dismissCompletion()
        }
    }

    private func restoreSession() {
        guard let state = session.load(), !state.tabs.isEmpty else {
            newTab()
            return
        }
        // The selection is tracked by identity rather than by index: skipping a
        // note that no longer exists shifts every later index, so the saved index
        // would point at a different tab than the one that was selected.
        var selectedIndex: Int?
        for (savedIndex, tabState) in state.tabs.enumerated() {
            let url = URL(fileURLWithPath: tabState.path)
            // A note deleted from disk since the last run is skipped: one missing
            // note must not stop the rest of the session from coming back.
            guard let package = try? store.open(url: url) else { continue }
            let untitled = tabState.isUntitled ?? looksUntitled(url)
            let tab = TabController(
                package: package,
                fontSize: Preferences.shared.fontSize,
                readOnly: false,
                isUntitled: untitled
            )
            let loaded = tab.load()
            tab.restore(state: tabState)
            tab.onTextChange = { [weak self] in self?.refreshTitles() }
            tab.onStatusChange = { [weak self] in self?.refreshStatusBar() }
            tab.onSaveError = { [weak self] message in self?.showBanner(message) }
            tabs.append(tab)
            if savedIndex == state.selectedIndex {
                selectedIndex = tabs.count - 1
            }
            if let bannerText = loaded.banner {
                showBanner(bannerText)
            }
        }
        if tabs.isEmpty {
            newTab()
        } else {
            // The selected tab was one of the skipped ones: fall back to the
            // nearest surviving index instead of showing nothing.
            currentIndex = selectedIndex ?? min(state.selectedIndex, tabs.count - 1)
            showCurrentTab()
        }
    }

    private func persistSession() {
        for tab in tabs { tab.flush() }
        let state = SessionState(
            tabs: tabs.map { $0.captureState() },
            selectedIndex: currentIndex
        )
        session.save(state)
    }

    // MARK: - Tabs

    @objc public func newTab() {
        guard let tab = makeTab() else { return }
        tabs.append(tab)
        currentIndex = tabs.count - 1
        showCurrentTab()
    }

    /// Builds a fresh untitled tab, or reports why it could not. Callers that are
    /// about to close a tab use this *before* removing anything, so a notes folder
    /// that refuses a new note leaves the window with an editor instead of blank.
    @discardableResult
    private func makeTab() -> TabController? {
        do {
            let package = try store.createUntitled()
            let tab = TabController(
                package: package,
                fontSize: Preferences.shared.fontSize,
                readOnly: false,
                isUntitled: true
            )
            tab.load()
            tab.onTextChange = { [weak self] in self?.refreshTitles() }
            tab.onStatusChange = { [weak self] in self?.refreshStatusBar() }
            tab.onSaveError = { [weak self] message in self?.showBanner(message) }
            return tab
        } catch {
            showBanner("Could not create a note: \(error.localizedDescription)")
            return nil
        }
    }

    /// The single tab a launch leaves behind: an empty untitled note nobody has
    /// touched. Opening a note reuses that slot instead of adding beside it, so
    /// one file opened from Finder does not leave a second, empty tab.
    private var isDisposablePlaceholder: Bool {
        guard tabs.count == 1, let tab = tabs.first else { return false }
        return tab.isUntitled
            && tab.textView.string.isEmpty
            && !tab.readOnly
    }

    @objc public func openNote(at url: URL) {
        guard let package = try? store.open(url: url) else {
            showBanner("That is not a Blot note.")
            return
        }

        let placeholder = isDisposablePlaceholder ? tabs.first : nil
        let tab = TabController(
            package: package,
            fontSize: Preferences.shared.fontSize,
            readOnly: false,
            isUntitled: false
        )
        tab.load()
        tab.onTextChange = { [weak self] in self?.refreshTitles() }
        tab.onStatusChange = { [weak self] in self?.refreshStatusBar() }
        tab.onSaveError = { [weak self] message in self?.showBanner(message) }

        if let placeholder {
            guard placeholder.flush() else {
                // Keep it: its in-memory state has not reached disk, so the
                // package is the only copy of what the user had.
                tabs.append(tab)
                currentIndex = tabs.count - 1
                showCurrentTab()
                showBanner("Could not save the previous note, so it was kept open.")
                return
            }
            placeholder.teardown()
            // Same rule as closing a tab: only an empty `Untitled…` note is
            // removed from disk. A named note or one with text is never deleted.
            if placeholder.isUntitled, packageIsEmpty(placeholder.package) {
                try? FileManager.default.removeItem(at: placeholder.package.url)
            }
            tabs.removeAll()
        }

        tabs.append(tab)
        currentIndex = tabs.count - 1
        showCurrentTab()
    }

    @objc public func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openNote(at: url)
    }

    @objc public func closeCurrentTab() {
        guard tabs.indices.contains(currentIndex) else { return }
        let tab = tabs[currentIndex]

        // A save that failed leaves the only copy of the note in memory: closing
        // the tab would discard it and stop the autosave retries, so keep the tab.
        guard tab.flush() else {
            showBanner("Could not save this note, so it was not closed.")
            return
        }

        // The replacement is built before anything is torn down: if the notes
        // folder refuses a new note, the close is abandoned and this tab stays
        // open rather than leaving the window with no editor at all.
        var replacement: TabController?
        if tabs.count == 1 {
            guard let made = makeTab() else { return }
            replacement = made
        }

        // One rule for the whole file: an empty, never-typed, writable, untitled
        // note is disposable; anything else is kept. A read-only note is one Blot
        // refused to write (corrupt, unreadable or from a newer version), so it is
        // the user's only copy and must survive even when it looks empty.
        let isDisposable = tab.isUntitled
            && tab.textView.string.isEmpty
            && !tab.readOnly
        tab.teardown()
        tabs.remove(at: currentIndex)

        if isDisposable, packageIsEmpty(tab.package) {
            try? FileManager.default.removeItem(at: tab.package.url)
        } else {
            closedTabURLs.append(tab.package.url)
        }

        if let replacement {
            tabs.append(replacement)
            currentIndex = 0
        } else {
            currentIndex = min(currentIndex, tabs.count - 1)
        }
        showCurrentTab()
    }

    @objc public func moveToTrash() {
        guard tabs.indices.contains(currentIndex) else { return }
        let tab = tabs[currentIndex]

        // Never move a note to the Trash while its last edits exist only in memory.
        guard tab.flush() else {
            showBanner("Could not save this note, so it was not moved to the Trash.")
            return
        }

        // Same rule as closing: the last tab is only given up once its
        // replacement exists.
        var replacement: TabController?
        if tabs.count == 1 {
            guard let made = makeTab() else { return }
            replacement = made
        }

        do {
            try Deletion.delete(contentsOf: tab.package.url)
        } catch {
            // Nothing closed, so the note created for the empty window is removed
            // again instead of being left behind as a stray.
            if let replacement {
                replacement.teardown()
                try? FileManager.default.removeItem(at: replacement.package.url)
            }
            showBanner("Could not move the note to the Trash: \(error.localizedDescription)")
            return
        }

        tab.teardown()
        tabs.remove(at: currentIndex)
        if let replacement {
            tabs.append(replacement)
            currentIndex = 0
        } else {
            currentIndex = min(currentIndex, tabs.count - 1)
        }
        showCurrentTab()
    }

    @objc public func nextTab() {
        guard tabs.count > 1 else { return }
        selectTab(at: (currentIndex + 1) % tabs.count)
    }

    @objc public func previousTab() {
        guard tabs.count > 1 else { return }
        selectTab(at: (currentIndex - 1 + tabs.count) % tabs.count)
    }

    public func selectTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        tabs[currentIndex].flush()
        currentIndex = index
        showCurrentTab()
    }

    private func refreshStatusBar() {
        guard tabs.indices.contains(currentIndex) else {
            statusBar.update(text: "")
            return
        }
        statusBar.update(text: tabs[currentIndex].statusText())
    }

    private func showCurrentTab() {
        guard tabs.indices.contains(currentIndex) else { return }
        for tab in tabs { tab.dismissCompletion() }
        container.subviews.forEach { $0.removeFromSuperview() }
        let scrollView = tabs[currentIndex].scrollView
        scrollView.frame = container.bounds
        scrollView.autoresizingMask = [.width, .height]
        container.addSubview(scrollView)
        window?.makeFirstResponder(tabs[currentIndex].textView)
        refreshTitles()
        refreshStatusBar()
        updateWindowTitleForBanner()
    }

    private func refreshTitles() {
        tabStrip.update(titles: tabs.map(\.displayTitle), selectedIndex: currentIndex)
    }

    private func updateWindowTitleForBanner() {
        window?.title = tabs.indices.contains(currentIndex) ? tabs[currentIndex].displayTitle : "Blot"
    }

    public func showBanner(_ message: String) {
        banner.show(message)
        bannerHeight.constant = 24
    }

    // MARK: - TabStripViewDelegate

    public func tabStripDidRequestNewTab(_ strip: TabStripView) { newTab() }

    public func tabStrip(_ strip: TabStripView, didSelect index: Int) { selectTab(at: index) }

    public func tabStrip(_ strip: TabStripView, didClose index: Int) {
        selectTab(at: index)
        closeCurrentTab()
    }

    public func tabStrip(_ strip: TabStripView, didRequestRename index: Int) {
        guard tabs.indices.contains(index) else { return }
        let tab = tabs[index]

        let alert = NSAlert()
        alert.messageText = "Rename note"
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = tab.title
        alert.window.appearance = AppDelegate.storedAppearance()
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.layout()
        alert.window.makeFirstResponder(field)
        field.selectText(nil)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        renameTab(at: index, to: name)
    }

    /// Moves the package on disk before tearing down its tab, so a failed move
    /// leaves the open note intact under its old name.
    @discardableResult
    func renameTab(at index: Int, to rawName: String) -> Bool {
        guard tabs.indices.contains(index) else { return false }
        let tab = tabs[index]
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != tab.title else { return false }

        let destination = tab.package.url
            .deletingLastPathComponent()
            .appendingPathComponent("\(name).note", isDirectory: true)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            showBanner("A note named \"\(name)\" already exists.")
            return false
        }

        let state = tab.captureState()

        guard tab.flush() else {
            showBanner("Could not save this note, so it was not renamed.")
            return false
        }

        do {
            try FileManager.default.moveItem(at: tab.package.url, to: destination)
        } catch {
            showBanner("Could not rename the note: \(error.localizedDescription)")
            return false
        }

        tab.teardown()

        do {
            let package = try store.open(url: destination)
            let replacement = TabController(
                package: package,
                fontSize: CGFloat(state.fontSize),
                readOnly: false,
                isUntitled: tab.isUntitled
            )
            replacement.load()
            replacement.restore(state: state)
            replacement.onTextChange = { [weak self] in self?.refreshTitles() }
            replacement.onStatusChange = { [weak self] in self?.refreshStatusBar() }
            replacement.onSaveError = { [weak self] message in self?.showBanner(message) }
            tabs[index] = replacement
            selectTab(at: index)
            return true
        } catch {
            tabs.remove(at: index)
            if tabs.isEmpty {
                newTab()
            } else {
                currentIndex = min(index, tabs.count - 1)
                showCurrentTab()
            }
            showBanner("The note was renamed, but it could not be reopened. Use File → Open…")
            return false
        }
    }

    public func flushAll() {
        for tab in tabs { tab.flush() }
    }

    /// Flushes every tab. Returns false if any tab still has unsaved changes.
    @discardableResult
    public func flushAllOrReportFailure() -> Bool {
        var allSaved = true
        for tab in tabs where !tab.flush() {
            allSaved = false
        }
        return allSaved
    }

    /// Checks the package on disk rather than relying on the editor's text view:
    /// another process may have written content since the tab was loaded.
    private func packageIsEmpty(_ package: NotePackage) -> Bool {
        guard let loaded = try? package.load() else { return false }
        guard loaded.readOnly == nil else { return false }
        return loaded.note.textLength == 0 && loaded.note.imageHashes.isEmpty
    }

    public func windowDidResignKey(_ notification: Notification) {
        for tab in tabs {
            tab.dismissCompletion()
        }
        flushAll()
    }

    /// AppKit has no appearance callback on `NSWindowDelegate` (the probe for
    /// `windowDidChangeEffectiveAppearance` never fired), so the container view
    /// reports it the documented way: `NSView.viewDidChangeEffectiveAppearance`.
    private final class AppearanceReportingView: NSView {
        var onAppearanceChange: (() -> Void)?

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            onAppearanceChange?()
        }
    }

    /// The main window. AppKit normally zooms on a titlebar double-click before
    /// the click reaches a view, so a double-click on a tab (which opens the
    /// rename dialog) also zoomed the window. Suppress the automatic zoom when
    /// the double-click lands on a tab, close button, or the new-tab button;
    /// the empty header keeps the standard titlebar behaviour.
    final class BlotWindow: NSWindow {
        private var suppressZoom = false

        func suppressZoomForCurrentEvent() {
            suppressZoom = true
        }

        override func sendEvent(_ event: NSEvent) {
            if event.type == .leftMouseDown {
                let onTab = event.clickCount == 2
                    && (windowController as? MainWindowController)?
                        .tabStrip.isTabControlPoint(inWindow: event.locationInWindow) == true
                suppressZoom = onTab
            }
            super.sendEvent(event)
        }

        override func performZoom(_ sender: Any?) {
            if suppressZoom {
                suppressZoom = false
                return
            }
            super.performZoom(sender)
        }
    }

    /// A window that may be taller than the screen. A capture run needs the
    /// whole demo note in one frame and the note is taller than this display's
    /// visible area; a normal launch keeps AppKit's clamping.
    private final class CaptureWindow: NSWindow {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
            frameRect
        }
    }

    public var currentTab: TabController? {
        tabs.indices.contains(currentIndex) ? tabs[currentIndex] : nil
    }

    @objc public func showPreferences(_ sender: Any?) {
        if preferencesController == nil {
            preferencesController = PreferencesWindowController()
        }
        preferencesController?.showWindow(nil)
        preferencesController?.window?.makeKeyAndOrderFront(nil)
    }

    /// True when `url` is an auto-created note in the app's own notes folder
    /// whose name still starts with "Untitled". Used for old sessions that
    /// predate the persisted `isUntitled` flag.
    private func looksUntitled(_ url: URL) -> Bool {
        let parent = url.deletingLastPathComponent().standardizedFileURL
        let folder = store.folderURL.standardizedFileURL
        return parent == folder
            && url.deletingPathExtension().lastPathComponent.hasPrefix("Untitled")
    }

    /// Save (⌘S). An untitled note has no user-chosen destination yet, so the
    /// first Save asks where to put it — the same flow as a standard editor.
    @objc public func saveCurrentTab(_ sender: Any?) {
        guard let tab = currentTab else { return }
        if tab.isUntitled {
            saveCurrentTabAs(sender)
        } else {
            _ = tab.flush()
        }
    }

    /// Save As… (⇧⌘S): always asks for a destination, then points the open tab
    /// at the new package so later saves/autosaves follow it.
    @objc public func saveCurrentTabAs(_ sender: Any?) {
        _ = saveCurrentTabAs()
    }

    @discardableResult
    public func saveCurrentTabAs() -> Bool {
        guard let tab = currentTab else { return false }
        guard tab.flush() else {
            showBanner("Could not save this note, so it was not saved to a new location.")
            return false
        }

        let panel = NSSavePanel()
        panel.title = "Save Note"
        panel.prompt = "Save"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.allowedContentTypes = [UTType(exportedAs: "com.tamvo.blot.note", conformingTo: .package)]
        panel.nameFieldStringValue = tab.title
        if tab.isUntitled {
            if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                panel.directoryURL = documents
            }
        } else {
            panel.directoryURL = tab.package.url.deletingLastPathComponent()
        }
        panel.appearance = AppDelegate.storedAppearance()

        guard panel.runModal() == .OK, var destination = panel.url else { return false }
        if destination.pathExtension.lowercased() != "note" {
            destination = destination.appendingPathExtension("note")
        }
        return saveTab(tab, to: destination)
    }

    /// Moves an untitled note out of the app's scratch folder (or copies an
    /// already-saved note) to `destination`, then adopts the new package.
    @discardableResult
    public func saveTab(_ tab: TabController, to destination: URL) -> Bool {
        let source = tab.package.url
        if source.standardizedFileURL == destination.standardizedFileURL {
            tab.adopt(package: tab.package, isUntitled: false)
            refreshTitles()
            updateWindowTitleForBanner()
            return true
        }
        guard tab.flush() else {
            showBanner("Could not save this note, so it was not saved to a new location.")
            return false
        }
        do {
            let fileManager = FileManager.default
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            if tab.isUntitled {
                try fileManager.moveItem(at: source, to: destination)
            } else {
                try fileManager.copyItem(at: source, to: destination)
            }
            let newPackage = try store.open(url: destination)
            tab.adopt(package: newPackage, isUntitled: false)
            refreshTitles()
            updateWindowTitleForBanner()
            return true
        } catch {
            showBanner("Could not save the note there: \(error.localizedDescription)")
            return false
        }
    }

    @objc public func zoomIn(_ sender: Any?) {
        guard let tab = currentTab else { return }
        tab.fontSize = min(32, tab.fontSize + 1)
    }

    @objc public func zoomOut(_ sender: Any?) {
        guard let tab = currentTab else { return }
        tab.fontSize = max(9, tab.fontSize - 1)
    }

    @objc public func actualSize(_ sender: Any?) {
        currentTab?.fontSize = Preferences.shared.fontSize
    }

    @objc public func growImage(_ sender: Any?) { currentTab?.textView.resizeImageInPlace(factor: 1.1) }

    @objc public func shrinkImage(_ sender: Any?) { currentTab?.textView.resizeImageInPlace(factor: 0.9) }

    @objc public func setAppearance(_ sender: NSMenuItem) {
        let value = (sender.representedObject as? String) ?? "system"
        Preferences.shared.appearance = Preferences.Appearance(rawValue: value) ?? .system
        DispatchQueue.main.async {
            AppDelegate.applyAppearance()
        }
    }

    @objc public func selectTabByNumber(_ sender: NSMenuItem) {
        selectTab(at: sender.tag - 1)
    }

    @objc public func revealCurrentNote(_ sender: Any?) {
        guard let url = currentTab?.package.url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc public func reopenClosedTab(_ sender: Any?) {
        while let url = closedTabURLs.popLast() {
            guard let package = try? store.open(url: url) else { continue }
            let tab = TabController(package: package, fontSize: Preferences.shared.fontSize, readOnly: false)
            tab.load()
            tab.onTextChange = { [weak self] in self?.refreshTitles() }
            tab.onStatusChange = { [weak self] in self?.refreshStatusBar() }
            tab.onSaveError = { [weak self] message in self?.showBanner(message) }
            tabs.append(tab)
            currentIndex = tabs.count - 1
            showCurrentTab()
            return
        }
    }

    public func saveStateOnQuit() {
        persistSession()
    }
}
