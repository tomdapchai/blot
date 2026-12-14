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
        attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: attributed.length)) { value, _, _ in
            if let attachment = value as? BlotAttachment {
                attachment.sizeSource = self
            }
        }
        storage.setAttributedString(attributed)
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

    private func apply(_ edit: TextEdit) {
        guard let storage = textStorage else { return }
        let whole = NSRange(location: 0, length: storage.length)
        guard shouldChangeText(in: whole, replacementString: edit.text) else { return }
        storage.replaceCharacters(in: whole, with: edit.text)
        storage.addAttributes(baseAttributes, range: NSRange(location: 0, length: storage.length))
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
        attachment.sizeSource = self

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
        setSelectedRange(NSRange(location: caret.location + insertion.length, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    // MARK: - Key handling

    public override func keyDown(with event: NSEvent) {
        if keyInterceptor?(event) == true { return }
        super.keyDown(with: event)
    }

    // MARK: - Change notification

    public override func didChangeText() {
        super.didChangeText()
        editorDelegate?.editorTextDidChange(self)
    }
}

extension EditorTextView: ImageSizing {
    public var availableWidth: CGFloat {
        let containerWidth = textContainer?.containerSize.width ?? bounds.width
        return max(40, containerWidth - textContainerInset.width * 2)
    }
}
