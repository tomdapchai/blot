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
    public var fontFamily: String?
    public var monospaced: Bool = true

    /// Consulted before the text view handles a key. Returning true means the
    /// key was consumed, so the completion panel can swallow Tab, Return, Esc
    /// and the arrow keys without subclassing.
    public var keyInterceptor: ((NSEvent) -> Bool)?

    public var isReadOnly: Bool = false {
        didSet { isEditable = !isReadOnly }
    }

    /// Called whenever the caret or selection moves, so the status bar can
    /// show the current line and column.
    public var onSelectionChange: (() -> Void)?

    /// Called on user interactions that bypass text changes (mouse clicks,
    /// right-clicks) so transient popups such as the completion list can
    /// dismiss themselves.
    public var onUserInteraction: (() -> Void)?

    /// A per-tab undo manager. Sharing the window's undo manager across tabs
    /// lets Undo revert an edit from another tab, and — after renaming a tab
    /// swaps its text view — leaves undo actions pointing at a removed view.
    public var customUndoManager: UndoManager?

    public override var undoManager: UndoManager? {
        customUndoManager ?? super.undoManager
    }

    public func clearUndo() {
        undoManager?.removeAllActions()
    }

    /// Line numbers in a gutter to the left of the text, like NotepadNext.
    public var showsLineNumbers = true {
        didSet {
            updateGutterWidth()
            needsDisplay = true
        }
    }

    private let lineNumberFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private(set) var gutterWidth: CGFloat = 0
    private var gutterDigits = 0

    private var leftTextPadding: CGFloat {
        showsLineNumbers ? Theme.textLeftPadding : Theme.textRightPadding
    }

    /// Total horizontal space occupied by gutter, text padding and right
    /// padding. TextKit keeps a symmetric inset, so half of this goes into
    /// `textContainerInset.width`; `textContainerOrigin` then places the
    /// container at the real asymmetric left edge.
    var horizontalContentInsets: CGFloat {
        gutterWidth + leftTextPadding + Theme.textRightPadding
    }

    public override var textContainerOrigin: NSPoint {
        NSPoint(x: gutterWidth + leftTextPadding, y: Theme.textInset)
    }

    private func syncTextContainerInsets() {
        textContainerInset = NSSize(
            width: horizontalContentInsets / 2,
            height: Theme.textInset
        )
        if let container = textContainer, container.widthTracksTextView {
            container.containerSize = NSSize(
                width: max(0, bounds.width - horizontalContentInsets),
                height: CGFloat.greatestFiniteMagnitude
            )
        }
    }

    /// Marks everything currently visible for repaint. Layout changes (typing,
    /// wrapping, resizing, font changes) can shift the gutter numbers and move
    /// the current-line band to a different rect; a full visible repaint is the
    /// only reliable way to clear those custom-drawn pieces before redrawing
    /// them, since TextKit's own invalidations only cover the text column.
    private func invalidateVisibleBackground() {
        let rect = visibleRect.width > 0 && visibleRect.height > 0 ? visibleRect : bounds
        guard rect.width > 0, rect.height > 0 else { return }
        setNeedsDisplay(rect)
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
        // TextKit 1 lays out the whole document unless this is on, and a full
        // layout on every scroll tick is what makes scrolling feel sticky.
        layoutManager?.allowsNonContiguousLayout = true
        autoresizingMask = [.width]
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = true
        syncTextContainerInsets()
        backgroundColor = Theme.backgroundColor()
        insertionPointColor = .textColor
        applyTheme(fontSize: fontSize, fontFamily: fontFamily, monospaced: monospaced)
        updateGutterWidth()
    }

    public func applyTheme(fontSize: CGFloat, monospaced: Bool) {
        applyTheme(fontSize: fontSize, fontFamily: fontFamily, monospaced: monospaced)
    }

    public func applyTheme(fontSize: CGFloat, fontFamily: String?, monospaced: Bool) {
        self.fontSize = fontSize
        self.fontFamily = fontFamily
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
            applyImageParagraphStyles(to: storage)
        }
        backgroundColor = Theme.backgroundColor()
        updateCurrentLineHighlight()
        invalidateVisibleBackground()
    }

    private func paragraphStyle(lineHeightMultiple: CGFloat) -> NSParagraphStyle {
        let font = Theme.editorFont(size: fontSize, family: fontFamily, monospaced: monospaced)
        let style = NSMutableParagraphStyle()
        style.defaultTabInterval = ("    " as NSString).size(withAttributes: [.font: font]).width
        style.tabStops = []
        style.lineHeightMultiple = lineHeightMultiple
        return style
    }

    public var baseAttributes: [NSAttributedString.Key: Any] {
        let font = Theme.editorFont(size: fontSize, family: fontFamily, monospaced: monospaced)
        return [
            .font: font,
            .foregroundColor: Theme.textColor(),
            .paragraphStyle: paragraphStyle(lineHeightMultiple: 1.2),
        ]
    }

    /// Attributes for an image's own paragraph. The 1.2 line-height multiple used
    /// for text is deliberately absent: a tall attachment line that inherits it
    /// grows by 20%, and the cell is drawn at the bottom of that taller fragment,
    /// leaving a band of white above the picture.
    public var imageAttributes: [NSAttributedString.Key: Any] {
        let font = Theme.editorFont(size: fontSize, family: fontFamily, monospaced: monospaced)
        return [
            .font: font,
            .foregroundColor: Theme.textColor(),
            .paragraphStyle: paragraphStyle(lineHeightMultiple: 1.0),
        ]
    }

    private func applyImageParagraphStyles(to storage: NSAttributedString) {
        let ns = storage.string as NSString
        let style = paragraphStyle(lineHeightMultiple: 1.0)
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard value is BlotAttachment, let mutable = storage as? NSMutableAttributedString else { return }
            var target = range
            // The newline that ends the image's paragraph belongs to the same
            // paragraph, and carries the paragraph style TextKit reads for it.
            if NSMaxRange(target) < ns.length, ns.character(at: NSMaxRange(target)) == 0x0A {
                target.length += 1
            }
            mutable.addAttribute(.paragraphStyle, value: style, range: target)
        }
    }

    var fullRange: NSRange {
        NSRange(location: 0, length: textStorage?.length ?? 0)
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if textStorage?.length ?? 0 > 0 {
            fitAttachmentsToWidth()
        }
        updateCurrentLineHighlight()
        invalidateVisibleBackground()
    }

    /// Gives every "fit to width" image a concrete width for the current column,
    /// so layout and drawing agree on its size. Runs on load and on resize.
    func fitAttachmentsToWidth() {
        guard let storage = textStorage, let container = textContainer, storage.length > 0 else { return }
        let available = availableWidth
        var changed = false

        storage.enumerateAttribute(.attachment, in: fullRange) { value, _, _ in
            guard let attachment = value as? BlotAttachment, attachment.fitsWidth else { return }
            let natural = attachment.imageProvider?.thumbnail(for: attachment.assetHash)?.size.width ?? available
            let newWidth = max(40, min(natural, available))
            if attachment.resolvedWidth.map({ abs($0 - newWidth) > 0.5 }) ?? true {
                attachment.resolvedWidth = newWidth
                changed = true
            }
        }

        guard changed else { return }
        layoutManager?.invalidateLayout(forCharacterRange: fullRange, actualCharacterRange: nil)
        layoutManager?.ensureLayout(for: container)
        needsDisplay = true
        updateCurrentLineHighlight()
    }

    public override func setSelectedRange(
        _ charRange: NSRange,
        affinity: NSSelectionAffinity,
        stillSelecting stillSelectingFlag: Bool
    ) {
        super.setSelectedRange(charRange, affinity: affinity, stillSelecting: stillSelectingFlag)
        stopScrollAnimation()
        updateCurrentLineHighlight()
        onSelectionChange?()
    }

    // MARK: - Line numbers

    private var cachedLineCount = 1

    private var lineCount: Int { cachedLineCount }

    private func recountLines() {
        guard let storage = textStorage, storage.length > 0 else {
            cachedLineCount = 1
            return
        }
        let ns = storage.string as NSString
        var lines = 1
        for index in 0..<ns.length where ns.character(at: index) == 0x0A { lines += 1 }
        cachedLineCount = lines
    }

    private func updateGutterWidth() {
        let digits = max(2, String(lineCount).count)
        let newWidth: CGFloat
        if showsLineNumbers {
            let digitWidth = ("8" as NSString).size(withAttributes: [.font: lineNumberFont]).width
            newWidth = ceil(digitWidth * CGFloat(digits)) + Theme.gutterPadding
        } else {
            newWidth = 0
        }
        if abs(newWidth - gutterWidth) <= 0.5, showsLineNumbers ? digits == gutterDigits : gutterDigits == 0 {
            return
        }
        gutterWidth = newWidth
        gutterDigits = showsLineNumbers ? digits : 0
        syncTextContainerInsets()
        // Changing the gutter changes the width available to the text, so image
        // attachments must be measured again or their lines keep the old height.
        if let container = textContainer, (textStorage?.length ?? 0) > 0 {
            layoutManager?.invalidateLayout(
                forCharacterRange: NSRange(location: 0, length: textStorage!.length),
                actualCharacterRange: nil
            )
            layoutManager?.ensureLayout(for: container)
        }
        needsDisplay = true
        updateCurrentLineHighlight()
        invalidateVisibleBackground()
    }

    public override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        drawCurrentLineHighlight(in: rect)
        guard showsLineNumbers,
              let layoutManager,
              let container = textContainer,
              let storage = textStorage
        else { return }

        let origin = textContainerOrigin

        // Gutter fill and its hairline, in the same flat palette as the tab bar.
        // This is drawn for an empty note too, so the left column never appears
        // only after the first character is typed and only under that line.
        Theme.gutterBackgroundColor().setFill()
        NSRect(x: 0, y: rect.minY, width: gutterWidth, height: rect.height).fill()
        if gutterWidth > 0 {
            Theme.gutterSeparatorColor().setFill()
            NSRect(x: gutterWidth - 1, y: rect.minY, width: 1, height: rect.height).fill()
        }

        if storage.length == 0 {
            drawLineNumber(1, atY: origin.y + 2)
            return
        }

        let ns = storage.string as NSString
        // Line numbers are painted in the gutter, outside TextKit's own dirty
        // rects. Always derive them from the visible rows, letting AppKit clip
        // to the dirty region, so a partial repaint can never leave shifted or
        // stale numbers behind.
        let visible = visibleRect.width > 0 && visibleRect.height > 0 ? visibleRect : rect
        let containerRect = visible.offsetBy(dx: -origin.x, dy: -origin.y)
        let visibleGlyphs = layoutManager.glyphRange(forBoundingRect: containerRect, in: container)
        guard visibleGlyphs.length > 0 else { return }

        let firstChar = layoutManager.characterIndexForGlyph(at: visibleGlyphs.location)
        var lineNumber = 1
        if firstChar > 0 {
            for index in 0..<min(firstChar, ns.length) where ns.character(at: index) == 0x0A {
                lineNumber += 1
            }
        }

        var glyphIndex = visibleGlyphs.location
        let limit = NSMaxRange(visibleGlyphs)
        while glyphIndex < limit {
            var lineGlyphs = NSRange()
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: &lineGlyphs)
            let charIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
            let startsLine = charIndex == 0 || ns.character(at: charIndex - 1) == 0x0A

            if startsLine {
                // Top-aligned, not centred: a line holding a tall image would
                // otherwise have its number floating in the middle of the image.
                drawLineNumber(lineNumber, atY: fragment.minY + origin.y + 2)
                lineNumber += 1
            }

            let next = NSMaxRange(lineGlyphs)
            if next <= glyphIndex { break }
            glyphIndex = next
        }
    }

    private func drawLineNumber(_ number: Int, atY y: CGFloat) {
        let label = "\(number)" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: lineNumberFont,
            .foregroundColor: Theme.lineNumberColor(),
        ]
        let size = label.size(withAttributes: attributes)
        label.draw(at: NSPoint(x: gutterWidth - size.width - 8, y: y), withAttributes: attributes)
    }


    // MARK: - Current line highlight

    private var highlightedLineRect: NSRect?

    /// The rect of the visual line holding the caret, in view coordinates.
    func currentLineHighlightRect() -> NSRect? {
        guard let layoutManager, let container = textContainer, let storage = textStorage else {
            return nil
        }
        let origin = textContainerOrigin
        let startX: CGFloat = (showsLineNumbers && gutterWidth > 0) ? gutterWidth : 0
        let width = max(0, bounds.width - startX)
        guard width > 0 else { return nil }
        let selection = selectedRange()
        let location = min(max(0, selection.location), storage.length)

        func fragmentRect(forGlyph glyph: Int) -> NSRect {
            layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        }

        let ns = storage.string as NSString
        let band: NSRect
        if storage.length == 0 {
            layoutManager.ensureLayout(for: container)
            let extra = layoutManager.extraLineFragmentRect
            band = extra.height > 0
                ? extra
                : NSRect(x: 0, y: 0, width: width, height: layoutManager.defaultLineHeight(for: font ?? NSFont.systemFont(ofSize: fontSize)))
        } else if location == storage.length,
                  ns.character(at: storage.length - 1) == 0x0A {
            layoutManager.ensureLayout(for: container)
            let extra = layoutManager.extraLineFragmentRect
            if extra.height > 0 {
                band = extra
            } else {
                let glyph = layoutManager.glyphIndexForCharacter(at: storage.length - 1)
                band = self.fragment(forGlyph: glyph, layoutManager)
            }
        } else {
            // Highlight the whole logical line, including every wrapped visual
            // row, rather than only the fragment under the caret.
            var lineStart = 0
            var lineEnd = 0
            var contentsEnd = 0
            ns.getLineStart(
                &lineStart,
                end: &lineEnd,
                contentsEnd: &contentsEnd,
                for: NSRange(location: min(location, ns.length), length: 0)
            )
            let range: NSRange
            if contentsEnd > lineStart {
                range = NSRange(location: lineStart, length: contentsEnd - lineStart)
            } else if lineStart < storage.length {
                // Blank line: include its newline glyph so the fragment exists.
                range = NSRange(location: lineStart, length: 1)
            } else {
                range = NSRange(location: lineStart, length: 0)
            }
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            if glyphRange.length > 0 {
                let first = fragmentRect(forGlyph: glyphRange.location)
                let last = fragmentRect(forGlyph: NSMaxRange(glyphRange) - 1)
                let minY = min(first.minY, last.minY)
                let maxY = max(first.maxY, last.maxY)
                band = NSRect(x: 0, y: minY, width: width, height: maxY - minY)
            } else if location < storage.length {
                band = self.fragment(forGlyph: layoutManager.glyphIndexForCharacter(at: location), layoutManager)
            } else {
                band = self.fragment(forGlyph: layoutManager.glyphIndexForCharacter(at: storage.length - 1), layoutManager)
            }
        }

        return NSRect(
            x: startX,
            y: band.minY + origin.y,
            width: width,
            height: band.height
        )
    }

    private func fragment(forGlyph glyph: Int, _ layoutManager: NSLayoutManager) -> NSRect {
        layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
    }

    private func drawCurrentLineHighlight(in rect: NSRect) {
        let lineRect = currentLineHighlightRect()
        // Remember exactly what was painted so the next caret move invalidates
        // the real band, not a rect computed from an older layout.
        highlightedLineRect = lineRect
        guard let lineRect, lineRect.intersects(rect) else { return }
        // Do not paint over the gutter; the highlight belongs to the page.
        Theme.currentLineColor().setFill()
        lineRect.intersection(rect).fill()
    }

    /// Invalidates only the line strips whose highlight changes, so moving the
    /// caret does not repaint the whole document (or its images).
    private func updateCurrentLineHighlight() {
        let newRect = currentLineHighlightRect()
        if let old = highlightedLineRect, old != newRect {
            setNeedsDisplay(old.insetBy(dx: -1, dy: -1))
        }
        if let newRect, newRect != highlightedLineRect {
            setNeedsDisplay(newRect)
        }
        highlightedLineRect = newRect
    }

    // MARK: - Note conversion

    public func setNote(_ note: Note) {
        guard let storage = textStorage else { return }
        let attributed = NSMutableAttributedString(
            attributedString: BlockConversion.attributedString(from: note, attributes: baseAttributes)
        )
        storage.setAttributedString(attributed)
        recountLines()
        wire(storage)
        fitAttachmentsToWidth()
        setSelectedRange(NSRange(location: 0, length: 0))
        clearUndo()
        updateCurrentLineHighlight()
        invalidateVisibleBackground()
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
        let ns = storage.string as NSString
        var range = selectedRange()

        // An auto-indented blank line holds only whitespace. Pasting onto it
        // should put the image on that line, not keep a stray blank line above
        // it, so the whitespace is part of the replaced range.
        if range.length == 0, range.location > 0 {
            var lineStart = 0
            var lineEnd = 0
            ns.getLineStart(
                &lineStart,
                end: &lineEnd,
                contentsEnd: nil,
                for: NSRange(location: min(range.location, ns.length), length: 0)
            )
            let prefix = ns.substring(with: NSRange(location: lineStart, length: range.location - lineStart))
            if !prefix.isEmpty, prefix.allSatisfy({ $0 == "\t" || $0 == " " }) {
                range = NSRange(location: lineStart, length: range.location - lineStart)
            }
        }

        if range.location > 0, ns.character(at: range.location - 1) != 0x0A {
            insertion.append(NSAttributedString(string: "\n", attributes: baseAttributes))
        }
        let imageCharacter = NSMutableAttributedString(attachment: attachment)
        imageCharacter.addAttributes(imageAttributes, range: NSRange(location: 0, length: imageCharacter.length))
        insertion.append(imageCharacter)
        insertion.append(NSAttributedString(string: "\n", attributes: imageAttributes))

        // Wire the attachment before it enters the storage. The cell decides the
        // glyph's size, and installing it after layout has run leaves the image
        // zero-sized until some unrelated edit forces a relayout — which looks
        // exactly like a paste that did nothing.
        attachment.sizeSource = self
        attachment.imageProvider = self
        attachment.attachmentCell = ImageAttachmentCell(attachment: attachment)
        if attachment.width == nil {
            attachment.fitsWidth = true
            let natural = editorDelegate?.editor(self, thumbnailFor: attachment.assetHash)?.size.width ?? availableWidth
            attachment.resolvedWidth = max(40, min(natural, availableWidth))
        }

        guard shouldChangeText(in: range, replacementString: insertion.string) else { return }
        storage.replaceCharacters(in: range, with: insertion)
        didChangeText()
        wire(storage)

        let inserted = NSRange(location: range.location, length: insertion.length)
        layoutManager?.invalidateLayout(forCharacterRange: inserted, actualCharacterRange: nil)
        layoutManager?.invalidateDisplay(forCharacterRange: inserted)
        if let container = textContainer {
            layoutManager?.ensureLayout(for: container)
        }
        setSelectedRange(NSRange(location: range.location + insertion.length, length: 0))
        scrollRangeToVisible(selectedRange())

        needsDisplay = true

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
        applyImageParagraphStyles(to: storage)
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
        // Growing or shrinking an image moves everything below it, and the
        // invalidated rect was computed from the old size, so repaint the view.
        updateCurrentLineHighlight()
        invalidateVisibleBackground()
        editorDelegate?.editorTextDidChange(self)
    }

    // MARK: - Scrolling

    /// Test hook: when nil the user's preference is read on every scroll event,
    /// so moving the slider in Preferences takes effect without reopening tabs.
    var scrollSpeedOverride: CGFloat?

    private var scrollAnimationTimer: Timer?
    private var scrollTarget: NSPoint?

    deinit {
        scrollAnimationTimer?.invalidate()
    }

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            stopScrollAnimation()
        }
    }

    /// Stops an in-flight eased scroll. Called on tab teardown and when the
    /// caret is moved programmatically so the ease never fights other scrolling.
    func stopScrollAnimation() {
        scrollAnimationTimer?.invalidate()
        scrollAnimationTimer = nil
        scrollTarget = nil
    }

    public override func scrollWheel(with event: NSEvent) {
        let speed = scrollSpeedOverride ?? CGFloat(Preferences.shared.scrollSpeed)
        guard let scrollView = enclosingScrollView else {
            super.scrollWheel(with: event)
            return
        }
        let clipView = scrollView.contentView

        // Precise (trackpad/Magic Mouse) deltas are already in points. A
        // line-based wheel reports lines, which NSScrollView would multiply by
        // its line scroll; do the same before applying our multiplier.
        let dx: CGFloat
        let dy: CGFloat
        if event.hasPreciseScrollingDeltas {
            dx = event.scrollingDeltaX * speed
            dy = event.scrollingDeltaY * speed
        } else {
            let line = scrollView.verticalLineScroll > 0 ? scrollView.verticalLineScroll : 19.2
            dx = event.scrollingDeltaX * scrollView.horizontalLineScroll * speed
            dy = event.scrollingDeltaY * line * speed
        }
        guard dx != 0 || dy != 0 else {
            super.scrollWheel(with: event)
            return
        }

        let base = scrollTarget ?? clipView.bounds.origin
        var origin = base
        origin.x -= dx
        origin.y -= dy
        let proposed = NSRect(origin: origin, size: clipView.bounds.size)
        origin = clipView.constrainBoundsRect(proposed).origin

        // In a real window, ease toward the accumulated target so high scroll
        // speeds and sparse wheel events still glide instead of jumping.
        let shouldAnimate = window != nil
            && scrollSpeedOverride == nil
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard shouldAnimate else {
            scrollTarget = nil
            clipView.scroll(to: origin)
            scrollView.reflectScrolledClipView(clipView)
            return
        }

        scrollTarget = origin
        startScrollAnimationIfNeeded()
    }

    private func startScrollAnimationIfNeeded() {
        guard scrollAnimationTimer == nil, scrollTarget != nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.stepScrollAnimation()
        }
        RunLoop.main.add(timer, forMode: .common)
        scrollAnimationTimer = timer
    }

    private func stepScrollAnimation() {
        guard let target = scrollTarget, let scrollView = enclosingScrollView else {
            stopScrollAnimation()
            return
        }
        let clipView = scrollView.contentView
        let current = clipView.bounds.origin
        let factor: CGFloat = 0.38
        var next = NSPoint(
            x: current.x + (target.x - current.x) * factor,
            y: current.y + (target.y - current.y) * factor
        )
        if abs(target.x - next.x) < 0.5 { next.x = target.x }
        if abs(target.y - next.y) < 0.5 { next.y = target.y }
        next = clipView.constrainBoundsRect(
            NSRect(origin: next, size: clipView.bounds.size)
        ).origin
        clipView.scroll(to: next)
        scrollView.reflectScrolledClipView(clipView)
        if abs(target.x - next.x) < 0.5 && abs(target.y - next.y) < 0.5 {
            stopScrollAnimation()
        }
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
        let origin = textContainerOrigin
        let containerPoint = NSPoint(
            x: point.x - origin.x,
            y: point.y - origin.y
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
        // Put the caret *after* the image, not before it. Clicking a picture
        // then pressing Backspace should delete the picture; with the caret
        // before it, Backspace deleted the newline in front of it and merged
        // the picture into the previous line.
        setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))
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

    /// Set while the pointer drags an image's edge to change its width.
    private var resizeDrag: (attachment: BlotAttachment, startWidth: CGFloat, startX: CGFloat, range: NSRange)?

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
        onUserInteraction?()
        guard let hit = attachmentHit(for: event) else {
            super.rightMouseDown(with: event)
            return
        }
        focus(hit.range)
        showImageMenu(at: convert(event.locationInWindow, from: nil))
    }

    public override func insertNewline(_ sender: Any?) {
        guard !isReadOnly, let storage = textStorage else {
            super.insertNewline(sender)
            return
        }

        let caret = selectedRange()
        let text = storage.string as NSString
        let anchor = min(max(0, caret.location), max(0, text.length))
        var lineStart = 0
        var lineEnd = 0
        text.getLineStart(
            &lineStart,
            end: &lineEnd,
            contentsEnd: nil,
            for: NSRange(location: anchor, length: 0)
        )

        var indentEnd = lineStart
        while indentEnd < lineEnd {
            let character = text.character(at: indentEnd)
            if character == 0x09 || character == 0x20 {
                indentEnd += 1
            } else {
                break
            }
        }

        // A whitespace-only line must not carry its indent forward, otherwise
        // pressing Return on an empty indented line would indent forever and
        // there would be no way to get back out.
        let lineHasContent = indentEnd < lineEnd
        let indent = lineHasContent && indentEnd > lineStart
            ? text.substring(with: NSRange(location: lineStart, length: indentEnd - lineStart))
            : ""

        insertText("\n" + indent, replacementRange: caret)
    }

    public override func mouseDown(with event: NSEvent) {
        onUserInteraction?()
        // Control-click is the other way a context menu opens on macOS; it
        // arrives as a left mouse down with the control modifier.
        if event.modifierFlags.contains(.control), let hit = attachmentHit(for: event) {
            focus(hit.range)
            showImageMenu(at: convert(event.locationInWindow, from: nil))
            return
        }

        if let hit = attachmentHit(for: event) {
            if event.clickCount == 2 {
                editorDelegate?.editor(self, requestZoom: hit.attachment.assetHash)
                return
            }
            // Clicking an image selects it and arms a horizontal resize: drag
            // left or right to change its width. This is the interaction people
            // expect from a pasted picture, and it keeps the caret on the image
            // so ⌥⌘↑/↓ and the context menu still work.
            focus(hit.range)
            let currentWidth = CGFloat(
                hit.attachment.resolvedWidth
                    ?? hit.attachment.width
                    ?? Double(ImageAttachmentCell(attachment: hit.attachment).cellSize().width)
            )
            resizeDrag = (hit.attachment, currentWidth, event.locationInWindow.x, hit.range)
            NSCursor.resizeLeftRight.set()
            return
        }

        super.mouseDown(with: event)
    }

    public override func mouseDragged(with event: NSEvent) {
        guard let drag = resizeDrag else {
            super.mouseDragged(with: event)
            return
        }
        let width = max(40, drag.startWidth + (event.locationInWindow.x - drag.startX))
        drag.attachment.width = Double(width)
        drag.attachment.fitsWidth = false
        drag.attachment.resolvedWidth = nil
        relayoutAttachment(drag.range)
    }

    public override func mouseUp(with event: NSEvent) {
        guard let drag = resizeDrag else {
            super.mouseUp(with: event)
            return
        }
        resizeDrag = nil
        NSCursor.iBeam.set()
        relayoutAttachment(drag.range)
    }

    // MARK: - Change notification

    public override func didChangeText() {
        super.didChangeText()
        updateCurrentLineHighlight()
        recountLines()
        let neededDigits = max(2, String(lineCount).count)
        if showsLineNumbers, neededDigits != gutterDigits {
            updateGutterWidth()
        }
        invalidateVisibleBackground()
        editorDelegate?.editorTextDidChange(self)
        onSelectionChange?()
    }
}

extension EditorTextView: ImageSizing {
    public var availableWidth: CGFloat {
        // With `widthTracksTextView` the container width already excludes the
        // text container inset, so subtracting it again makes images narrower
        // than the text column. With word wrap off the container is deliberately
        // unbounded, so fit images to the visible column instead of 10^7 points.
        if let container = textContainer,
           container.widthTracksTextView,
           container.containerSize.width > 1 {
            return max(40, container.containerSize.width)
        }
        return max(40, bounds.width - horizontalContentInsets)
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
