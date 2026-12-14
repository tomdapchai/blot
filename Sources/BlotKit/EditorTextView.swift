import AppKit
import NoteCore

public protocol EditorTextViewDelegate: AnyObject {
    func editorTextDidChange(_ editor: EditorTextView)
    func editor(_ editor: EditorTextView, storeImage data: Data) -> String?
    func editor(_ editor: EditorTextView, thumbnailFor hash: String) -> NSImage?
    func editor(_ editor: EditorTextView, fullImageFor hash: String) -> NSImage?
    func editor(_ editor: EditorTextView, requestZoom hash: String)
}

public final class EditorTextView: NSTextView {
    public weak var editorDelegate: EditorTextViewDelegate?
    public var pasteboard: NSPasteboard = .general
    public var fontSize: CGFloat = Theme.editorFontSize
    public var monospaced: Bool = true

    /// Consulted before the text view handles a key. Returning true means the
    /// key was consumed, so the completion panel can swallow Tab, Return, Esc
    /// and the arrow keys without subclassing.
    public var keyInterceptor: ((NSEvent) -> Bool)?

    public var isReadOnly: Bool = false {
        didSet { isEditable = !isReadOnly }
    }

    // NSTextView has two designated initializers. `init(frame:)` is the one that
    // builds the whole TextKit 1 stack, and AppKit routes it back through
    // `init(frame:textContainer:)` on the dynamic class, so the container form
    // must be overridden too or AppKit hits an unimplemented initializer.
    public override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configure()
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    public required init?(coder: NSCoder) { return nil }

    // MARK: - Setup

    private func configure() {
        isRichText = true
        importsGraphics = true
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        allowsUndo = true

        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        smartInsertDeleteEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false

        isHorizontallyResizable = false
        isVerticallyResizable = true
        autoresizingMask = [.width]
        textContainerInset = NSSize(width: Theme.textInset, height: Theme.textInset)
        textContainer?.widthTracksTextView = true
        textContainer?.containerSize = NSSize(
            width: 0,
            height: CGFloat.greatestFiniteMagnitude
        )
        backgroundColor = Theme.backgroundColor()
        insertionPointColor = .textColor
        applyTheme(fontSize: fontSize, monospaced: monospaced)
    }

    public func applyTheme(fontSize: CGFloat, monospaced: Bool) {
        self.fontSize = fontSize
        self.monospaced = monospaced
        let attributes = baseAttributes
        font = attributes[.font] as? NSFont
        typingAttributes = attributes
        if let storage = textStorage, storage.length > 0 {
            storage.addAttributes(attributes, range: NSRange(location: 0, length: storage.length))
            storage.addAttribute(
                .paragraphStyle,
                value: attributes[.paragraphStyle] as Any,
                range: NSRange(location: 0, length: storage.length)
            )
        }
        backgroundColor = Theme.backgroundColor()
    }

    public var baseAttributes: [NSAttributedString.Key: Any] {
        let font = Theme.editorFont(size: fontSize, monospaced: monospaced)
        let style = NSMutableParagraphStyle()
        style.defaultTabInterval = ("    " as NSString).size(withAttributes: [.font: font]).width
        style.tabStops = []
        style.lineHeightMultiple = 1.2
        return [
            .font: font,
            .foregroundColor: Theme.textColor(),
            .paragraphStyle: style,
        ]
    }

    var fullRange: NSRange {
        NSRange(location: 0, length: textStorage?.length ?? 0)
    }

    // MARK: - Note conversion

    public func setNote(_ note: Note) {
        guard let storage = textStorage else { return }
        let attributed = NSMutableAttributedString(
            attributedString: BlockConversion.attributedString(from: note, attributes: baseAttributes)
        )
        storage.setAttributedString(attributed)
        wire(storage)
        setSelectedRange(NSRange(location: 0, length: 0))
    }

    public func noteContents() -> Note {
        BlockConversion.note(from: textStorage ?? NSAttributedString())
    }

    // MARK: - Indentation

    public override func insertTab(_ sender: Any?) {
        guard !isReadOnly else { return }
        insertText("\t", replacementRange: selectedRange())
    }

    public override func insertBacktab(_ sender: Any?) {
        outdentSelection(sender)
    }

    @objc public func indentSelection(_ sender: Any?) {
        guard !isReadOnly, let storage = textStorage else { return }
        apply(Indenting.indent(storage.string, selection: selectedRange()))
    }

    @objc public func outdentSelection(_ sender: Any?) {
        guard !isReadOnly, let storage = textStorage else { return }
        apply(Indenting.outdent(storage.string, selection: selectedRange()))
    }

    /// Applies an indentation transform without ever replacing the storage as a
    /// whole: a whole-storage replacement turns every image attachment into a
    /// literal placeholder character. Only two outcomes are legal here — nothing
    /// changed, or exactly the edits the transform reported, applied atomically.
    private func apply(_ edit: TextEdit) {
        guard let storage = textStorage else { return }
        guard edit.text != storage.string else { return }
        precondition(
            !edit.changes.isEmpty,
            "Indenting produced changed text without a change list"
        )

        let changes = edit.changes.sorted { $0.location < $1.location }
        let start = changes[0].location
        let end = changes.map { $0.location + $0.removedLength }.max() ?? start

        // Every change lies inside [start, end], so nothing before `start` moves:
        // the union's text keeps its offset and grows by the changes' net length.
        // That slice of `edit.text` is exactly what replaces the union, which is
        // what the gate must report for undo to be able to reverse the whole edit.
        let delta = changes.reduce(0) { total, change in
            total + (change.inserted as NSString).length - change.removedLength
        }
        let replacement = (edit.text as NSString)
            .substring(with: NSRange(location: start, length: end - start + delta))

        // One gate for the whole transform: a veto leaves the document untouched
        // and the accepted edit is a single undo step.
        guard shouldChangeText(
            in: NSRange(location: start, length: end - start),
            replacementString: replacement
        ) else { return }

        // Last to first, so every earlier location is still valid. Characters
        // outside the changed ranges — attachments included — are never touched.
        for change in changes.reversed() {
            storage.replaceCharacters(
                in: NSRange(location: change.location, length: change.removedLength),
                with: change.inserted
            )
            let inserted = (change.inserted as NSString).length
            if inserted > 0 {
                // Only the newly inserted characters are given attributes, so an
                // indented line keeps its tab stops without restyling its text.
                storage.addAttribute(
                    .paragraphStyle,
                    value: baseAttributes[.paragraphStyle] as Any,
                    range: NSRange(location: change.location, length: inserted)
                )
            }
        }

        didChangeText()
        setSelectedRange(edit.selection)
    }

    // MARK: - Paste

    /// Only `pasteboard` is ever read. `super.paste` is deliberately never
    /// called: it reads `NSPasteboard.general`, which would ignore the injected
    /// pasteboard and let a test read (or import) the user's real clipboard.
    /// Content the text view does not handle is a no-op.
    public override func paste(_ sender: Any?) {
        guard !isReadOnly else { return }

        // An image paste is all-or-nothing: when the delegate cannot store the
        // asset there is no hash to point at, so nothing is inserted.
        if let data = ImagePaste.imageData(from: pasteboard) {
            guard let hash = editorDelegate?.editor(self, storeImage: data) else { return }
            insertImageAttachment(hash: hash, width: nil)
            return
        }

        if let text = pasteboard.string(forType: .string) {
            insertText(text, replacementRange: selectedRange())
        }
    }

    public func insertImageAttachment(hash: String, width: Double?) {
        guard !isReadOnly, let storage = textStorage else { return }
        let attachment = BlotAttachment(hash: hash, width: width)

        let insertion = NSMutableAttributedString()
        let caret = selectedRange()
        let ns = storage.string as NSString
        if caret.location > 0, ns.character(at: caret.location - 1) != 0x0A {
            insertion.append(NSAttributedString(string: "\n", attributes: baseAttributes))
        }
        insertion.append(NSAttributedString(attachment: attachment))
        insertion.append(NSAttributedString(string: "\n", attributes: baseAttributes))

        guard shouldChangeText(in: caret, replacementString: insertion.string) else { return }
        storage.replaceCharacters(in: caret, with: insertion)
        didChangeText()
        wire(storage)
        setSelectedRange(NSRange(location: caret.location + insertion.length, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    // MARK: - Images

    /// Gives every image attachment the editor as its size and image source and
    /// installs the drawing cell. Idempotent: an attachment that already has a
    /// cell keeps it, so a second pass cannot orphan a cell AppKit is using.
    private func wire(_ storage: NSAttributedString) {
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            guard let attachment = value as? BlotAttachment else { return }
            attachment.sizeSource = self
            attachment.imageProvider = self
            // `NSTextAttachment` lazily hands out a plain default cell, so a nil
            // check is not enough: replace anything that is not already ours.
            if !(attachment.attachmentCell is ImageAttachmentCell) {
                attachment.attachmentCell = ImageAttachmentCell(attachment: attachment)
            }
        }
    }

    /// The attachment at `index`, or immediately before it. A click on the
    /// right half of a wide attachment glyph resolves to the trailing insertion
    /// index, so the preceding character has to be considered too.
    private func attachment(at index: Int) -> BlotAttachment? {
        guard let storage = textStorage else { return nil }
        for candidate in [index, index - 1] where candidate >= 0 && candidate < storage.length {
            if let attachment = storage.attribute(.attachment, at: candidate, effectiveRange: nil) as? BlotAttachment {
                return attachment
            }
        }
        return nil
    }

    private func attachmentAtCaret() -> (BlotAttachment, NSRange)? {
        guard let storage = textStorage, storage.length > 0 else { return nil }
        let caret = selectedRange()

        for candidate in [caret.location, max(0, caret.location - 1)] where candidate < storage.length {
            var range = NSRange()
            if let attachment = storage.attribute(.attachment, at: candidate, effectiveRange: &range) as? BlotAttachment {
                return (attachment, range)
            }
        }

        // The caret sits after the trailing newline right after an insertion,
        // so fall back to the caret's whole paragraph: an image owns its line.
        let ns = storage.string as NSString
        let anchor = min(max(0, caret.location), max(0, ns.length - 1))
        var lineStart = 0
        var lineEnd = 0
        ns.getLineStart(&lineStart, end: &lineEnd, contentsEnd: nil, for: NSRange(location: anchor, length: 0))

        var index = lineStart
        while index < lineEnd {
            var range = NSRange()
            if let attachment = storage.attribute(.attachment, at: index, effectiveRange: &range) as? BlotAttachment {
                return (attachment, range)
            }
            index = max(index + 1, NSMaxRange(range))
        }
        return nil
    }

    /// Returns false when there is no image to resize, so the caller can pass
    /// the key event on instead of swallowing it.
    @discardableResult
    public func resizeImageInPlace(factor: CGFloat) -> Bool {
        guard let (attachment, range) = attachmentAtCaret() else { return false }
        let current = attachment.width
            ?? Double(attachment.attachmentCell?.cellSize().width ?? availableWidth)
        attachment.width = max(40, current * Double(factor))
        relayoutAttachment(range)
        return true
    }

    @objc public func fitImageToWidth() {
        guard let (attachment, range) = attachmentAtCaret() else { return }
        attachment.width = nil
        relayoutAttachment(range)
    }

    public func resetImageSize() {
        guard let (attachment, range) = attachmentAtCaret() else { return }
        attachment.width = nil
        relayoutAttachment(range)
    }

    /// Asks the delegate to show the full-resolution asset in the overlay. The
    /// bitmap is read there, on demand, and nowhere on the drawing path.
    @objc public func openFullSize() {
        guard let (attachment, _) = attachmentAtCaret() else { return }
        editorDelegate?.editor(self, requestZoom: attachment.assetHash)
    }

    private func relayoutAttachment(_ range: NSRange) {
        textStorage?.edited(.editedAttributes, range: range, changeInLength: 0)
        layoutManager?.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        layoutManager?.invalidateDisplay(forCharacterRange: range)
        editorDelegate?.editorTextDidChange(self)
    }

    // MARK: - Key handling

    public override func keyDown(with event: NSEvent) {
        if keyInterceptor?(event) == true { return }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains([.option, .command]) {
            // `specialKey` alone is not dependable for arrows once Option is
            // down, so the raw key codes act as the fallback. The key is only
            // consumed when an image was actually resized.
            if event.specialKey == .downArrow || event.keyCode == 125 {
                if resizeImageInPlace(factor: 1.1) { return }
            }
            if event.specialKey == .upArrow || event.keyCode == 126 {
                if resizeImageInPlace(factor: 0.9) { return }
            }
        }
        super.keyDown(with: event)
    }

    // MARK: - Context menu

    /// The attachment under a mouse event and its range, using the container
    /// coordinates `characterIndexForInsertion(at:)` expects. A click on the
    /// right half of a wide attachment resolves to the trailing insertion index,
    /// so the preceding character is considered too.
    func attachmentHit(for event: NSEvent) -> (attachment: BlotAttachment, range: NSRange)? {
        let point = convert(event.locationInWindow, from: nil)
        let containerPoint = NSPoint(
            x: point.x - textContainerInset.width,
            y: point.y - textContainerInset.height
        )
        let index = characterIndexForInsertion(at: containerPoint)
        guard let storage = textStorage else { return nil }
        for candidate in [index, index - 1] where candidate >= 0 && candidate < storage.length {
            var range = NSRange()
            if let attachment = storage.attribute(.attachment, at: candidate, effectiveRange: &range) as? BlotAttachment {
                return (attachment, range)
            }
        }
        return nil
    }

    /// Puts the caret on an attachment before its menu opens. Every action in
    /// the menu works from the caret, and a right-click does not move it, so
    /// without this "Larger" and the rest would act on whatever the caret
    /// happened to be near instead of the image that was clicked.
    private func focus(_ range: NSRange) {
        setSelectedRange(NSRange(location: range.location, length: 0))
    }

    public override func menu(for event: NSEvent) -> NSMenu? {
        guard let hit = attachmentHit(for: event) else { return super.menu(for: event) }
        focus(hit.range)
        // Control-click reaches AppKit's context-menu path, which asks for this
        // menu and then augments whatever it is given. Showing ours here and
        // returning nil keeps that path clean too.
        showImageMenu(at: convert(event.locationInWindow, from: nil))
        return nil
    }

    private var isShowingImageMenu = false

    func imageMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Larger", action: #selector(MainWindowController.growImage(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Smaller", action: #selector(MainWindowController.shrinkImage(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Fit to Width", action: #selector(EditorTextView.fitImageToWidth), keyEquivalent: "")
        menu.addItem(withTitle: "Open Full Size", action: #selector(EditorTextView.openFullSize), keyEquivalent: "")
        return menu
    }

    /// Shows the image menu directly instead of letting AppKit present the one
    /// `menu(for:)` returns.
    ///
    /// AppKit augments a context menu shown from a text view with its own
    /// "AutoFill" submenu, and it does that in the presentation path, on a menu
    /// this view never sees: the returned menu holds only the four image actions
    /// at every delegate callback (checked at `menuNeedsUpdate`, `menuWillOpen`,
    /// after the open and at `menuDidClose`), yet the menu on screen carries
    /// AutoFill. Presenting the menu ourselves is the only way to keep it to the
    /// four actions. `menu(for:)` stays overridden for the paths that ask for a
    /// menu rather than pop one up.
    private func showImageMenu(at point: NSPoint) {
        // The menu runs its own event-tracking loop, so a second request that
        // arrives while it is up must not open a second menu on top of it.
        guard !isShowingImageMenu else { return }
        isShowingImageMenu = true
        defer { isShowingImageMenu = false }
        imageMenu().popUp(positioning: nil, at: point, in: self)
    }

    public override func rightMouseDown(with event: NSEvent) {
        guard let hit = attachmentHit(for: event) else {
            super.rightMouseDown(with: event)
            return
        }
        focus(hit.range)
        showImageMenu(at: convert(event.locationInWindow, from: nil))
    }

    public override func mouseDown(with event: NSEvent) {
        // Control-click is the other way a context menu opens on macOS; it
        // arrives as a left mouse down with the control modifier.
        if event.modifierFlags.contains(.control), let hit = attachmentHit(for: event) {
            focus(hit.range)
            showImageMenu(at: convert(event.locationInWindow, from: nil))
            return
        }
        if event.clickCount == 2 {
            // `characterIndexForInsertion(at:)` takes view coordinates, so the
            // point must not have the text container inset subtracted.
            let point = convert(event.locationInWindow, from: nil)
            let index = characterIndexForInsertion(at: point)
            if let attachment = attachment(at: index) {
                editorDelegate?.editor(self, requestZoom: attachment.assetHash)
                return
            }
        }
        super.mouseDown(with: event)
    }

    // MARK: - Change notification

    public override func didChangeText() {
        super.didChangeText()
        editorDelegate?.editorTextDidChange(self)
    }
}

extension EditorTextView: ImageSizing {
    public var availableWidth: CGFloat {
        // With `widthTracksTextView` the container width already excludes the
        // text container inset, so subtracting it again makes images narrower
        // than the text column.
        if let container = textContainer, container.containerSize.width > 1 {
            return max(40, container.containerSize.width)
        }
        return max(40, bounds.width - textContainerInset.width * 2)
    }
}

extension EditorTextView: ImageProviding {
    public func thumbnail(for hash: String) -> NSImage? {
        editorDelegate?.editor(self, thumbnailFor: hash)
    }

    public func fullImage(for hash: String) -> NSImage? {
        editorDelegate?.editor(self, fullImageFor: hash)
    }
}
