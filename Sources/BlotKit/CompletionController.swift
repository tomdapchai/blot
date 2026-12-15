import AppKit
import NoteCore

/// Notepad++-style word completion: no dictionary, only the words already in
/// the note. The panel is a borderless child window shown and hidden with no
/// animation, and every key it consumes is routed through
/// `EditorTextView.keyInterceptor` so an input method that is mid-composition
/// keeps every keystroke it needs.
public final class CompletionController: NSObject {
    private unowned let textView: EditorTextView
    private var index = WordIndex()
    private var rebuildWork: DispatchWorkItem?
    private var panel: NSPanel?
    private var tableView: NSTableView?
    private var items: [String] = []
    private var partialRange: NSRange?

    public var isEnabled = true {
        didSet {
            if !isEnabled {
                dismiss()
            }
        }
    }

    public init(textView: EditorTextView) {
        self.textView = textView
        super.init()
        rebuildNow()
        textView.keyInterceptor = { [weak self] event in
            self?.handle(event) ?? false
        }
    }

    // MARK: - Index

    public func rebuildNow() {
        index.rebuild(from: textView.string)
    }

    /// Counts completed debounced rebuild passes. Nothing in the app reads it;
    /// it exists so a test can prove the debounce settles instead of putting
    /// itself back on the queue.
    private(set) var rebuildPasses = 0

    /// The index is never rebuilt on the keystroke path: the rebuild happens
    /// 150 ms after typing stops. The work item re-renders the panel itself and
    /// never calls `refresh()`, which would schedule another rebuild and keep
    /// the timer alive forever.
    public func scheduleRebuild() {
        rebuildWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.rebuildNow()
            self.rebuildPasses += 1
            self.updatePanel()
        }
        rebuildWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    public func suggestions(forPrefix prefix: String) -> [String] {
        guard prefix.count >= 2 else { return [] }
        return index.suggestions(for: prefix, limit: 8)
    }

    // MARK: - Word under the caret

    public func currentPartialWord() -> String? {
        let text = textView.string as NSString
        let caret = textView.selectedRange().location
        guard caret <= text.length else { return nil }

        var start = caret
        while start > 0, CompletionController.isWordCharacter(text.character(at: start - 1)) {
            start -= 1
        }
        guard start < caret else { return nil }
        return text.substring(with: NSRange(location: start, length: caret - start))
    }

    func currentPartialWordRange() -> NSRange? {
        guard let word = currentPartialWord() else { return nil }
        let caret = textView.selectedRange().location
        return NSRange(location: caret - (word as NSString).length, length: (word as NSString).length)
    }

    static func isWordCharacter(_ character: unichar) -> Bool {
        guard let scalar = UnicodeScalar(character) else { return false }
        return CharacterSet.alphanumerics.contains(scalar) || character == 0x5F
    }

    // MARK: - Presentation

    public func shouldShowPanel(hasMarkedText: Bool) -> Bool {
        guard isEnabled, !hasMarkedText else { return false }
        guard let word = currentPartialWord(), word.count >= 2 else { return false }
        return !suggestions(forPrefix: word).isEmpty
    }

    public func refresh() {
        scheduleRebuild()
        updatePanel()
    }

    private func updatePanel() {
        let hasMarked = textView.hasMarkedText()
        guard shouldShowPanel(hasMarkedText: hasMarked), let word = currentPartialWord() else {
            dismiss()
            return
        }
        items = suggestions(forPrefix: word)
        partialRange = currentPartialWordRange()
        showPanel()
    }

    private func showPanel() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        tableView?.reloadData()
        guard let range = partialRange else { return }
        // `firstRect(forCharacterRange:)` already answers in screen coordinates,
        // which is the space a window frame lives in; converting again would
        // move the panel off the caret.
        let caretRect = textView.firstRect(
            forCharacterRange: NSRange(location: range.location + range.length, length: 0),
            actualRange: nil
        )
        let height = CGFloat(min(items.count, 8)) * 20 + 4
        let size = NSSize(width: 220, height: height)
        var origin = NSPoint(x: caretRect.minX, y: caretRect.minY - height)
        // Keep the popup on screen: flip it above the caret when there is not
        // enough room below (e.g. typing on the last line at the bottom edge),
        // and clamp horizontally so the list never hangs off the display.
        if let visible = (textView.window?.screen ?? NSScreen.main)?.visibleFrame {
            if origin.y < visible.minY + 6 {
                origin.y = caretRect.maxY + 2
            }
            origin.x = min(max(origin.x, visible.minX + 6), visible.maxX - size.width - 6)
            origin.y = min(max(origin.y, visible.minY + 6), visible.maxY - size.height - 6)
        }
        panel.appearance = textView.window?.appearance
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        if panel.parent == nil {
            textView.window?.addChildWindow(panel, ordered: .above)
        }
        if let selected = tableView?.selectedRow, selected < 0, !items.isEmpty {
            tableView?.selectRowIndexes([0], byExtendingSelection: false)
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 160),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = true
        panel.hasShadow = false
        panel.backgroundColor = .controlBackgroundColor
        panel.animationBehavior = .none
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true

        let table = NSTableView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("word"))
        column.width = 200
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 20
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = false
        scroll.autoresizingMask = [.width, .height]
        scroll.frame = panel.contentView?.bounds ?? .zero
        panel.contentView?.addSubview(scroll)
        tableView = table
        return panel
    }

    @objc private func rowClicked() {
        guard let row = tableView?.clickedRow, row >= 0, row < items.count else { return }
        accept(completion: items[row])
    }

    // MARK: - Keys

    /// Returns true only when the key was actually consumed. A panel that is
    /// hidden, a panel with nothing to offer, or a key it does not own must fall
    /// through untouched so typing and input-method composition are never
    /// disturbed. The marked-text check is repeated here on purpose: the panel
    /// can still be on screen when an input method starts composing, and a Tab
    /// or an arrow consumed mid-composition is visible corruption.
    public func handle(_ event: NSEvent) -> Bool {
        guard isVisible, !textView.hasMarkedText() else { return false }
        guard !items.isEmpty else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            dismiss()
            return false
        }
        // `NSEvent.SpecialKey` ships no `escape` member, so the key is matched
        // by its scalar value and by the physical key code.
        if event.keyCode == 53 || event.specialKey == NSEvent.SpecialKey(rawValue: 0x1B) {
            dismiss()
            return true
        }
        switch event.specialKey {
        case .some(.carriageReturn), .some(.enter), .some(.tab):
            accept(completion: selectedItem ?? items.first)
            return true
        case .some(.downArrow):
            moveSelection(by: 1)
            return true
        case .some(.upArrow):
            moveSelection(by: -1)
            return true
        case .some(.home), .some(.end), .some(.pageUp), .some(.pageDown),
             .some(.leftArrow), .some(.rightArrow):
            // Navigation keys that move the caret elsewhere: the popup no
            // longer belongs to the caret, so let them through and dismiss.
            dismiss()
            return false
        default:
            if flags.contains(.option) || flags.contains(.control) {
                dismiss()
            }
            return false
        }
    }

    private var selectedItem: String? {
        guard let row = tableView?.selectedRow, row >= 0, row < items.count else { return nil }
        return items[row]
    }

    private func moveSelection(by delta: Int) {
        guard !items.isEmpty else { return }
        let current = tableView?.selectedRow ?? 0
        let next = min(max(0, current + delta), items.count - 1)
        tableView?.selectRowIndexes([next], byExtendingSelection: false)
    }

    /// Replaces only the partial word under the caret. The range is recomputed
    /// here rather than trusted from the last `updatePanel()`: the panel's
    /// stored range is captured when it opens, so further typing, a caret move,
    /// or an IME commit between opening and accepting would make it stale. The
    /// stored range is only a fallback for a caret that no longer sits in a word.
    public func accept(completion: String?) {
        guard let completion else {
            dismiss()
            return
        }
        let range = currentPartialWordRange() ?? partialRange
        guard let range, range.location <= (textView.string as NSString).length else {
            dismiss()
            return
        }
        textView.insertText(completion, replacementRange: range)
        dismiss()
    }

    public var isVisible: Bool { panel?.parent != nil }

    public func dismiss() {
        panel?.parent?.removeChildWindow(panel!)
        panel?.orderOut(nil)
        items = []
    }
}

extension CompletionController: NSTableViewDataSource, NSTableViewDelegate {
    public func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    public func tableView(
        _ tableView: NSTableView,
        viewFor tableColumn: NSTableColumn?,
        row: Int
    ) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("cell")
        let label: NSTextField
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField {
            label = reused
        } else {
            label = NSTextField(labelWithString: "")
            label.identifier = identifier
            label.font = Theme.editorFont(size: 12, monospaced: false)
        }
        label.stringValue = items[row]
        return label
    }
}
