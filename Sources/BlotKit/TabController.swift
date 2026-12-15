import AppKit
import NoteCore

public final class TabController: NSObject, EditorTextViewDelegate {
    public private(set) var package: NotePackage
    public let textView: EditorTextView
    public let scrollView: NSScrollView
    public private(set) var readOnly: Bool

    /// True for an auto-created note that has never been written somewhere the
    /// user chose with Save. Its package lives in the app's notes folder as a
    /// crash-safe backing store until the first Save asks for a destination.
    public private(set) var isUntitled: Bool

    private var cache: ImageCache
    private var autosave: AutosaveController?
    private var completion: CompletionController?
    private var scrollObserver: NSObjectProtocol?
    private var loadedNote: Note = Note(blocks: [])
    /// Set by `editor(_:storeImage:)` when an asset has just been written. The
    /// note cannot be saved yet: the editor inserts the attachment *after* the
    /// delegate returns, and `NotePackage.save` garbage-collects every asset the
    /// saved note does not reference, so a save at store time would delete the
    /// file the paste just wrote. The first change after a store is that
    /// insertion, and it saves straight away instead of waiting for the debounce.
    private var storedAssetAwaitingSave = false

    public var onTextChange: (() -> Void)?
    public var onStatusChange: (() -> Void)?

    /// Called with a user-facing message when a save fails, so the window can
    /// show a banner instead of the failure living only in the console.
    public var onSaveError: ((String) -> Void)?

    /// Why the note is read-only, as reported by the last `load()`. The window
    /// shows the matching banner; `readOnly` alone cannot say why.
    public private(set) var readOnlyReason: ReadOnlyReason?

    public init(
        package: NotePackage,
        fontSize: CGFloat,
        readOnly: Bool,
        isUntitled: Bool = false
    ) {
        self.package = package
        self.readOnly = readOnly
        self.isUntitled = isUntitled
        self.cache = ImageCache(packageURL: package.url)
        self.scrollView = NSScrollView()
        self.textView = EditorTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        super.init()

        textView.editorDelegate = self
        textView.isReadOnly = readOnly
        textView.applyTheme(fontSize: fontSize, fontFamily: Preferences.shared.fontFamily, monospaced: Preferences.shared.monospacedFont)
        textView.isContinuousSpellCheckingEnabled = Preferences.shared.spellCheck
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        textView.customUndoManager = UndoManager()
        textView.onSelectionChange = { [weak self] in self?.onStatusChange?() }
        textView.onUserInteraction = { [weak self] in self?.completion?.dismiss() }
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.backgroundColor()

        autosave = AutosaveController { [weak self] in self?.saveNow() ?? true }
        autosave?.onDirtyChange = { [weak self] _ in self?.onTextChange?() }
        completion = CompletionController(textView: textView)
        // Any scroll (wheel, scroller, find jump) moves the caret away from
        // the popup's pinned screen rect; dismissing avoids a stale list.
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: nil
        ) { [weak self] _ in
            self?.completion?.dismiss()
        }
        applyPreferences()
    }

    /// Applies the current editor preferences to this tab. Called at creation
    /// and whenever Preferences changes, so toggles and sliders take effect on
    /// open notes instead of only on the next tab.
    public func applyPreferences() {
        let prefs = Preferences.shared
        textView.applyTheme(fontSize: textView.fontSize, fontFamily: prefs.fontFamily, monospaced: prefs.monospacedFont)
        textView.isContinuousSpellCheckingEnabled = prefs.spellCheck
        textView.showsLineNumbers = prefs.showLineNumbers
        completion?.isEnabled = prefs.autoComplete
        applyWordWrap(prefs.wordWrap)
    }

    private func applyWordWrap(_ wrap: Bool) {
        if wrap {
            textView.isHorizontallyResizable = false
            textView.autoresizingMask = [.width]
            textView.textContainer?.widthTracksTextView = true
            let available = scrollView.contentSize.width
            textView.textContainer?.containerSize = NSSize(
                width: available,
                height: CGFloat.greatestFiniteMagnitude
            )
            if available > 1 {
                textView.frame.size.width = available
            }
            scrollView.hasHorizontalScroller = false
        } else {
            textView.isHorizontallyResizable = true
            textView.autoresizingMask = []
            textView.textContainer?.widthTracksTextView = false
            textView.textContainer?.containerSize = NSSize(
                width: CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude
            )
            // Force the text view to grow to its widest line so the horizontal
            // scroller has somewhere to scroll to.
            let used = textView.layoutManager?.usedRect(for: textView.textContainer!) ?? .zero
            let width = max(scrollView.contentSize.width, used.width + textView.horizontalContentInsets)
            textView.setFrameSize(NSSize(width: ceil(width), height: textView.frame.height))
            scrollView.hasHorizontalScroller = true
        }
        textView.fitAttachmentsToWidth()
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    public var title: String { package.name }

    /// True while edits have not yet reached disk (or a save failed).
    public var isDirty: Bool { autosave?.isDirty ?? false }

    /// The tab label: `*` marks a note whose latest changes are not saved, and
    /// an untitled note always carries it because it has no chosen destination
    /// yet (the same distinction NotepadNext draws with its red/blue icon).
    public var displayTitle: String {
        (isDirty || isUntitled) ? "\(title) *" : title
    }

    public var fontSize: CGFloat {
        get { textView.fontSize }
        set { textView.applyTheme(fontSize: newValue, fontFamily: Preferences.shared.fontFamily, monospaced: Preferences.shared.monospacedFont) }
    }

    @discardableResult
    public func load() -> LoadedNote {
        let loaded = (try? package.load()) ?? LoadedNote(note: Note(blocks: []))
        loadedNote = loaded.note
        if let reason = loaded.readOnly {
            readOnly = true
            readOnlyReason = reason
            textView.isReadOnly = true
        }
        textView.setNote(loaded.note)
        return loaded
    }

    @discardableResult
    public func saveNow() -> Bool {
        // Nothing to write, so nothing failed: a read-only note is already saved.
        guard !readOnly else { return true }
        let note = textView.noteContents()
        do {
            try package.save(note)
            loadedNote = note
            return true
        } catch {
            NSLog("Blot: save failed for \(package.url.path): \(error)")
            onSaveError?("Could not save this note: \(error.localizedDescription)")
            return false
        }
    }

    @discardableResult
    public func flush() -> Bool {
        autosave?.flush() ?? true
    }

    /// Points the tab at a new package after Save As / first Save. The content,
    /// caret, undo history and view stay in place; only the on-disk identity
    /// and image cache change.
    public func adopt(package newPackage: NotePackage, isUntitled: Bool) {
        package = newPackage
        self.isUntitled = isUntitled
        cache = ImageCache(packageURL: newPackage.url)
        textView.needsDisplay = true
    }

    public func dismissCompletion() {
        completion?.dismiss()
    }

    public func statusText() -> String {
        let text = textView.string as NSString
        let selection = textView.selectedRange()
        let anchor = min(max(0, selection.location), text.length)

        var line = 1
        var lineStart = 0
        if anchor > 0 {
            for index in 0..<anchor where text.character(at: index) == 0x0A {
                line += 1
                lineStart = index + 1
            }
        }
        let column = anchor - lineStart + 1

        var lines = 1
        for index in 0..<text.length where text.character(at: index) == 0x0A {
            lines += 1
        }

        let lineLabel = lines == 1 ? "1 line" : "\(lines) lines"
        let characterLabel = text.length == 1 ? "1 character" : "\(text.length) characters"
        var status = "Ln \(line), Col \(column)    ·    \(lineLabel)    ·    \(characterLabel)    ·    UTF-8"
        if readOnly {
            status += "    ·    READ-ONLY"
        }
        return status
    }

    public func teardown() {
        autosave?.stop()
        completion?.dismiss()
        if let observer = scrollObserver {
            NotificationCenter.default.removeObserver(observer)
            scrollObserver = nil
        }
        textView.clearUndo()
        textView.stopScrollAnimation()
    }

    public func captureState() -> TabState {
        let origin = scrollView.contentView.bounds.origin
        let selection = textView.selectedRange()
        return TabState(
            path: package.url.path,
            caret: selection.location,
            selectionLength: selection.length,
            scrollX: Double(origin.x),
            scrollY: Double(origin.y),
            fontSize: Double(textView.fontSize),
            isUntitled: isUntitled
        )
    }

    public func restore(state: TabState) {
        fontSize = CGFloat(state.fontSize)
        let length = (textView.string as NSString).length
        let location = min(max(0, state.caret), length)
        let selectionLength = min(max(0, state.selectionLength), max(0, length - location))
        textView.setSelectedRange(NSRange(location: location, length: selectionLength))
        scrollView.contentView.scroll(to: NSPoint(x: state.scrollX, y: state.scrollY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    // MARK: - EditorTextViewDelegate

    public func editorTextDidChange(_ editor: EditorTextView) {
        autosave?.markDirty()
        // The change that follows an image store is the editor inserting the
        // attachment. Saving here is what makes a pasted screenshot durable and
        // what keeps the asset out of the next save's garbage collection; every
        // other change waits for the debounce.
        if storedAssetAwaitingSave {
            storedAssetAwaitingSave = false
            autosave?.flush()
        }
        completion?.refresh()
        onTextChange?()
        onStatusChange?()
    }

    public func editor(_ editor: EditorTextView, storeImage data: Data) -> String? {
        // A read-only note is never modified, its assets included: the note on
        // disk could not reference the new file anyway.
        guard !readOnly else { return nil }

        let prepared = (try? ImageCompression.compress(
            data,
            maxDimension: Assets.maxPixelDimension,
            quality: Assets.compressionQuality
        )) ?? data
        do {
            let hash = try package.writeAsset(prepared)
            storedAssetAwaitingSave = true
            return hash
        } catch {
            NSLog("Blot: could not store image: \(error)")
            return nil
        }
    }

    public func editor(_ editor: EditorTextView, thumbnailFor hash: String) -> NSImage? {
        cache.thumbnail(hash: hash)
    }

    public func editor(_ editor: EditorTextView, fullImageFor hash: String) -> NSImage? {
        cache.fullImage(hash: hash)
    }

    public func editor(_ editor: EditorTextView, requestZoom hash: String) {
        guard let image = cache.fullImage(hash: hash), let window = textView.window else { return }
        ImageOverlayView.present(image: image, in: window)
    }
}
