import AppKit
import NoteCore
import Testing
@testable import BlotKit

@MainActor
final class CompletionControllerTests {
    /// Windows are kept alive here: the completion panel is a child window, so
    /// `isVisible` can only be true while the editor still has a window, and an
    /// unreferenced window would be deallocated straight away.
    private var windows: [NSWindow] = []

    private func makeEditor(_ text: String) -> EditorTextView {
        let editor = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        editor.textContainer?.containerSize = NSSize(width: 584, height: 4000)
        editor.string = text
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView?.addSubview(editor)
        windows.append(window)
        return editor
    }

    private func keyEvent(_ key: NSEvent.SpecialKey, keyCode: UInt16 = 48) -> NSEvent {
        let characters = String(Character(key.unicodeScalar))
        return NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    @Test func SuggestsWordsFromDocument() {
        let editor = makeEditor("mango mango banana")
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        #expect(controller.suggestions(forPrefix: "man") == ["mango"])
    }

    @Test func RequiresTwoCharacters() {
        let editor = makeEditor("mango")
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        #expect(controller.suggestions(forPrefix: "m") == [])
    }

    @Test func ExcludesTheWordBeingTyped() {
        let editor = makeEditor("mango")
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        #expect(controller.suggestions(forPrefix: "mango") == [])
    }

    @Test func PartialWordRangeIsDetectedAtCaret() {
        let editor = makeEditor("the mang")
        editor.setSelectedRange(NSRange(location: 8, length: 0))
        let controller = CompletionController(textView: editor)
        #expect(controller.currentPartialWord() == "mang")
    }

    @Test func PartialWordIsNilAtWhitespace() {
        let editor = makeEditor("the ")
        editor.setSelectedRange(NSRange(location: 4, length: 0))
        let controller = CompletionController(textView: editor)
        #expect(controller.currentPartialWord() == nil)
    }

    @Test func AcceptInsertsCompletionAndMovesCaret() {
        let editor = makeEditor("mango mango\nman")
        editor.setSelectedRange(NSRange(location: 15, length: 0))
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        controller.accept(completion: "mango")
        #expect(editor.string == "mango mango\nmango")
        #expect(editor.selectedRange() == NSRange(location: 17, length: 0))
    }

    @Test func MarkedTextSuppressesSuggestions() {
        // The note has to hold a word the partial word can still grow into:
        // `WordIndex` never suggests the word that is already complete, so a
        // note containing only "mango" has nothing to offer for "mango".
        let editor = makeEditor("mango mangoes")
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        #expect(!(controller.shouldShowPanel(hasMarkedText: true)))
        #expect(controller.shouldShowPanel(hasMarkedText: false))
    }

    @Test func DebouncedRebuildSettlesWithoutReschedulingItself() async throws {
        let editor = makeEditor("mango mango")
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        let controller = CompletionController(textView: editor)

        // The index is stale until the debounce fires: this is the only place
        // the typed text reaches `WordIndex`, and it is off the keystroke path.
        editor.string = "mango mango zebra"
        controller.scheduleRebuild()

        try await Task.sleep(for: .milliseconds(400))
        let settled = controller.rebuildPasses
        #expect(settled == 1)
        #expect(controller.suggestions(forPrefix: "zeb") == ["zebra"])

        // A rebuild that re-rendered by calling `refresh()` would queue another
        // pass every 150 ms forever and this count would keep growing.
        try await Task.sleep(for: .milliseconds(400))
        #expect(controller.rebuildPasses == settled)
    }

    @Test func AcceptUsesTheCaretRangeNotTheStaleOne() {
        let editor = makeEditor("mango mango\nman")
        editor.setSelectedRange(NSRange(location: 15, length: 0))
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        controller.refresh()

        // The user keeps typing before accepting.
        editor.insertText("go", replacementRange: NSRange(location: 15, length: 0))
        controller.accept(completion: "mango")

        #expect(editor.string == "mango mango\nmango")
    }

    @Test func MarkedTextBlocksKeyHandling() {
        let editor = makeEditor("mango mangoes man")
        editor.setSelectedRange(NSRange(location: 19, length: 0))
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        controller.refresh()
        #expect(controller.isVisible)

        editor.setMarkedText("m", selectedRange: NSRange(location: 1, length: 0),
                             replacementRange: NSRange(location: 19, length: 0))

        #expect(controller.handle(keyEvent(.tab)) == false)
        controller.dismiss()
    }
}
