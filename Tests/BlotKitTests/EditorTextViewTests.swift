import AppKit
import NoteCore
import Testing
@testable import BlotKit

/// Supplies an undo manager, which a text view outside a window does not have.
private final class UndoHost: NSObject, NSTextViewDelegate {
    let undoManager = UndoManager()
    func undoManager(for view: NSTextView) -> UndoManager? { undoManager }
}

/// Refuses every replacement, like a read-only or validating delegate would.
private final class VetoingDelegate: NSObject, NSTextViewDelegate {
    func textView(
        _ textView: NSTextView,
        shouldChangeTextIn affectedCharRange: NSRange,
        replacementString: String?
    ) -> Bool {
        false
    }
}

/// Refuses only the replacement at one location, so a transform that gates its
/// edits one at a time can be caught applying the others first.
private final class RangeVetoingDelegate: NSObject, NSTextViewDelegate {
    let vetoedLocation: Int

    init(vetoedLocation: Int) { self.vetoedLocation = vetoedLocation }

    func textView(
        _ textView: NSTextView,
        shouldChangeTextIn affectedCharRange: NSRange,
        replacementString: String?
    ) -> Bool {
        affectedCharRange.location != vetoedLocation
    }
}

private final class FakeEditorDelegate: EditorTextViewDelegate {
    var storedImage: Data?
    var hashToReturn: String? = "hash1"
    var changeCount = 0
    var zoomRequest: String?

    func editorTextDidChange(_ editor: EditorTextView) { changeCount += 1 }
    func editor(_ editor: EditorTextView, storeImage data: Data) -> String? {
        storedImage = data
        return hashToReturn
    }
    func editor(_ editor: EditorTextView, thumbnailFor hash: String) -> NSImage? { nil }
    func editor(_ editor: EditorTextView, fullImageFor hash: String) -> NSImage? { nil }
    func editor(_ editor: EditorTextView, requestZoom hash: String) { zoomRequest = hash }
}

@MainActor
final class EditorTextViewTests {
    private func makeEditor() -> EditorTextView {
        let editor = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        editor.textContainer?.containerSize = NSSize(width: 584, height: 4000)
        editor.string = ""
        return editor
    }

    private func scratchPasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("blot-test-\(UUID().uuidString)"))
        pasteboard.clearContents()
        return pasteboard
    }

    private func pngData() -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        return rep.representation(using: .png, properties: [:])!
    }

    @Test func PasteInsertsPlainTextAndDropsRichFormatting() {
        let editor = makeEditor()
        let pasteboard = scratchPasteboard()
        let rich = NSAttributedString(
            string: "bold",
            attributes: [.font: NSFont.boldSystemFont(ofSize: 42)]
        )
        let rtf = try! rich.data(
            from: NSRange(location: 0, length: rich.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        pasteboard.declareTypes([.rtf, .string], owner: nil)
        pasteboard.setData(rtf, forType: .rtf)
        pasteboard.setString("bold", forType: .string)
        editor.pasteboard = pasteboard

        editor.paste(nil)

        #expect(editor.string == "bold")
        let font = editor.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        #expect(font?.pointSize == Theme.editorFontSize)
    }

    @Test func PasteOfImageStoresAssetAndInsertsAttachment() {
        let editor = makeEditor()
        let fake = FakeEditorDelegate()
        editor.editorDelegate = fake
        let pasteboard = scratchPasteboard()
        let data = pngData()
        pasteboard.declareTypes([.png], owner: nil)
        pasteboard.setData(data, forType: .png)
        editor.pasteboard = pasteboard

        editor.paste(nil)

        #expect(fake.storedImage == data)
        #expect(editor.string == "\u{FFFC}\n")
        #expect(editor.noteContents().imageHashes == ["hash1"])
    }

    @Test func ImagePasteAddsLeadingBreakWhenCaretFollowsText() {
        let editor = makeEditor()
        let fake = FakeEditorDelegate()
        editor.editorDelegate = fake
        let pasteboard = scratchPasteboard()
        pasteboard.declareTypes([.png], owner: nil)
        pasteboard.setData(pngData(), forType: .png)
        editor.pasteboard = pasteboard
        editor.string = "abc"
        editor.setSelectedRange(NSRange(location: 3, length: 0))

        editor.paste(nil)

        #expect(editor.string == "abc\n\u{FFFC}\n")
        // The paste splits the paragraph the caret sits in, so the image owns its
        // own paragraph: the text run, exactly one placeholder, and the newline
        // that closes the image's paragraph.
        #expect(editor.noteContents().blocks == [
            .text("abc\n"),
            .image(hash: "hash1", width: nil),
            .text("\n"),
        ])
    }

    @Test func StoreImageFailureInsertsNothing() {
        let editor = makeEditor()
        let fake = FakeEditorDelegate()
        fake.hashToReturn = nil
        editor.editorDelegate = fake
        let pasteboard = scratchPasteboard()
        pasteboard.declareTypes([.png], owner: nil)
        pasteboard.setData(pngData(), forType: .png)
        editor.pasteboard = pasteboard

        editor.paste(nil)

        #expect(editor.string == "")
    }

    @Test func TabInsertsLiteralTab() {
        let editor = makeEditor()
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.insertTab(nil)
        #expect(editor.string == "\t")
    }

    @Test func BacktabOutdentsCurrentLine() {
        let editor = makeEditor()
        editor.string = "\tx"
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        editor.insertBacktab(nil)
        #expect(editor.string == "x")
        #expect(editor.selectedRange() == NSRange(location: 1, length: 0))
    }

    @Test func IndentAndOutdentSelectionActions() {
        let editor = makeEditor()
        editor.string = "a\nb"
        editor.setSelectedRange(NSRange(location: 0, length: 3))
        editor.indentSelection(nil)
        #expect(editor.string == "\ta\n\tb")
        editor.outdentSelection(nil)
        #expect(editor.string == "a\nb")
    }

    @Test func DelegateIsNotifiedOfTextChanges() {
        let editor = makeEditor()
        let fake = FakeEditorDelegate()
        editor.editorDelegate = fake
        editor.insertText("hello", replacementRange: NSRange(location: 0, length: 0))
        #expect(fake.changeCount > 0)
    }

    @Test func IndentIsUndoable() {
        let editor = makeEditor()
        let host = UndoHost()
        editor.delegate = host
        // A text view with no window has no undo manager, and without a run loop
        // emitting events every edit would land in one undo group, so a single
        // undo would revert the setup typing as well. Group explicitly instead,
        // the way two separate user actions would group.
        host.undoManager.groupsByEvent = false

        host.undoManager.beginUndoGrouping()
        editor.insertText("a\nb", replacementRange: NSRange(location: 0, length: 0))
        host.undoManager.endUndoGrouping()

        editor.setSelectedRange(NSRange(location: 0, length: 3))

        host.undoManager.beginUndoGrouping()
        editor.indentSelection(nil)
        host.undoManager.endUndoGrouping()
        #expect(editor.string == "\ta\n\tb")

        host.undoManager.undo()
        #expect(editor.string == "a\nb")
    }

    @Test func VetoedIndentLeavesTheDocumentUntouched() {
        let editor = makeEditor()
        editor.setNote(Note(blocks: [.text("a\n"), .image(hash: "img", width: nil), .text("b\n")]))
        let veto = VetoingDelegate()
        editor.delegate = veto
        editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))

        editor.indentSelection(nil)

        #expect(editor.string.hasPrefix("a\n"))
        #expect(editor.noteContents().imageHashes == ["img"])
    }

    @Test func IndentIsAllOrNothingWhenOneRangeIsVetoed() {
        let editor = makeEditor()
        editor.string = "a\nb"
        editor.setSelectedRange(NSRange(location: 0, length: 3))
        // Only the first line is refused. Gating per change would indent the
        // second line before noticing the veto.
        editor.delegate = RangeVetoingDelegate(vetoedLocation: 0)

        editor.indentSelection(nil)

        #expect(editor.string == "a\nb")
    }

    @Test func SingleLineIndentIsUndoable() {
        let editor = makeEditor()
        let host = UndoHost()
        editor.delegate = host
        host.undoManager.groupsByEvent = false

        host.undoManager.beginUndoGrouping()
        editor.insertText("hello", replacementRange: NSRange(location: 0, length: 0))
        host.undoManager.endUndoGrouping()

        editor.setSelectedRange(NSRange(location: 0, length: 5))

        host.undoManager.beginUndoGrouping()
        editor.indentSelection(nil)
        host.undoManager.endUndoGrouping()
        #expect(editor.string == "\thello")

        host.undoManager.undo()
        #expect(editor.string == "hello")
    }

    @Test func OutdentWithoutIndentationKeepsImages() {
        let editor = makeEditor()
        editor.setNote(Note(blocks: [
            .text("plain line\n"),
            .image(hash: "img", width: nil),
            .text("another\n"),
        ]))
        editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))

        editor.outdentSelection(nil)

        #expect(editor.noteContents().imageHashes == ["img"])
    }

    @Test func IndentPreservesImageAttachments() {
        let editor = makeEditor()
        editor.setNote(Note(blocks: [
            .text("first\n"),
            .image(hash: "img", width: nil),
            .text("second\n"),
        ]))
        editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))
        editor.indentSelection(nil)
        #expect(editor.noteContents().imageHashes == ["img"])
        #expect(editor.string.hasPrefix("\tfirst"))
    }

    @Test func PasteReadsOnlyTheInjectedPasteboard() {
        let editor = makeEditor()
        let pasteboard = scratchPasteboard()          // cleared, holds nothing
        editor.pasteboard = pasteboard
        editor.insertText("before", replacementRange: NSRange(location: 0, length: 0))
        editor.setSelectedRange(NSRange(location: 6, length: 0))

        editor.paste(nil)

        #expect(editor.string == "before")
    }

    @Test func ReadOnlyDisablesPasteAndTyping() {
        let editor = makeEditor()
        editor.isReadOnly = true
        editor.pasteboard = scratchPasteboard()
        editor.pasteboard.setString("nope", forType: .string)
        editor.paste(nil)
        #expect(editor.string == "")
        #expect(!(editor.isEditable))
    }

    @Test func AvailableWidthMatchesContainerWidth() {
        let editor = makeEditor()
        editor.textContainer?.containerSize = NSSize(width: 600, height: 4000)
        #expect(editor.availableWidth == 600)
    }

    @Test func ResizeReturnsFalseWhenNoImageIsNearCaret() {
        let editor = makeEditor()
        editor.string = "just text"
        editor.setSelectedRange(NSRange(location: 4, length: 0))
        #expect(editor.resizeImageInPlace(factor: 1.1) == false)
    }

    // MARK: - Context menu

    /// An editor inside a real window, with one image as the first thing in the
    /// document. The image sits at the very top of the text container, so a
    /// point a little inside the inset is inside the image and nothing else,
    /// which makes the hit test below independent of baseline arithmetic.
    private func makeWindowEditor() -> (NSWindow, EditorTextView) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let editor = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        editor.textContainer?.containerSize = NSSize(width: 584, height: 4000)
        window.contentView = editor
        editor.setNote(Note(blocks: [.image(hash: "img", width: nil), .text("\nbelow\n")]))
        editor.layoutManager?.ensureLayout(for: editor.textContainer!)
        return (window, editor)
    }

    private func rightClick(
        _ editor: EditorTextView,
        in window: NSWindow,
        at viewPoint: NSPoint
    ) -> NSEvent {
        let event = NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: editor.convert(viewPoint, to: nil),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )
        return event!
    }

    @Test func RightClickOnAnImageOffersTheImageMenu() {
        let (window, editor) = makeWindowEditor()
        let inset = editor.textContainerInset
        let event = rightClick(editor, in: window, at: NSPoint(x: inset.width + 20, y: inset.height + 20))

        // `menu(for:)` presents the menu itself (AppKit would otherwise add its
        // own AutoFill submenu to it), so the menu's contents are checked on the
        // menu builder and the hit test on the view.
        #expect(editor.attachmentHit(for: event) != nil)
        let menu = editor.imageMenu()

        #expect(menu.items.map(\.title) == ["Larger", "Smaller", "Fit to Width", "Open Full Size"])
        #expect(menu.items[0].action == #selector(MainWindowController.growImage(_:)))
        #expect(menu.items[1].action == #selector(MainWindowController.shrinkImage(_:)))
        #expect(menu.items[2].action == #selector(EditorTextView.fitImageToWidth))
        #expect(menu.items[3].action == #selector(EditorTextView.openFullSize))
        // A nil target is what routes the action through the responder chain:
        // the window controller for the two resizes, the text view for the rest.
        #expect(menu.items.allSatisfy { $0.target == nil })
    }

    @Test func RightClickOnTextDoesNotOfferTheImageMenu() {
        let (window, editor) = makeWindowEditor()
        let inset = editor.textContainerInset
        let event = rightClick(editor, in: window, at: NSPoint(x: inset.width + 20, y: inset.height + 300))

        #expect(editor.attachmentHit(for: event) == nil)
    }

    @Test func TheImageMenuDoesNotCarrySystemItems() {
        let (_, editor) = makeWindowEditor()

        let menu = editor.imageMenu()

        // AppKit appends its AutoFill submenu when it presents a context menu,
        // so anything without an action and without a submenu would be a system
        // item that slipped in.
        #expect(menu.items.allSatisfy { $0.action != nil })
        #expect(menu.items.allSatisfy { $0.submenu == nil })
    }

    @Test func OpenFullSizeAsksForTheImageAtTheCaret() {
        let editor = makeEditor()
        let fake = FakeEditorDelegate()
        editor.editorDelegate = fake
        editor.setNote(Note(blocks: [.text("before\n"), .image(hash: "img", width: nil), .text("\nafter\n")]))
        editor.setSelectedRange(NSRange(location: 7, length: 0))

        editor.openFullSize()

        #expect(fake.zoomRequest == "img")
    }

    @Test func FitToWidthClearsTheStoredWidth() {
        let editor = makeEditor()
        editor.setNote(Note(blocks: [.image(hash: "img", width: 240), .text("\nafter\n")]))
        editor.setSelectedRange(NSRange(location: 0, length: 0))

        editor.fitImageToWidth()

        #expect(editor.noteContents().blocks.first == .image(hash: "img", width: nil))
    }

    @Test func ResizeWorksRightAfterInsert() {
        let editor = makeEditor()
        editor.insertImageAttachment(hash: "h", width: nil)

        #expect(editor.resizeImageInPlace(factor: 1.1) == true)
        guard case .image(_, let width)? = editor.noteContents().blocks.first(where: {
            if case .image = $0 { return true }
            return false
        }) else {
            Issue.record("no image block")
            return
        }
        #expect(width != nil)
    }
}
