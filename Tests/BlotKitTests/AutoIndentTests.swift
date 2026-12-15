import AppKit
import NoteCore
import Testing
@testable import BlotKit

@MainActor
final class AutoIndentTests {
    private func makeEditor() -> EditorTextView {
        let editor = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        editor.textContainer?.containerSize = NSSize(width: 584, height: 4000)
        editor.string = ""
        return editor
    }

    @Test func ReturnCarriesTheCurrentIndent() {
        let editor = makeEditor()
        editor.insertText("root\n\tchild", replacementRange: NSRange(location: 0, length: 0))
        editor.setSelectedRange(NSRange(location: 11, length: 0))

        editor.insertNewline(nil)

        #expect(editor.string == "root\n\tchild\n\t")
    }

    @Test func ReturnCarriesSpaceIndent() {
        let editor = makeEditor()
        editor.insertText("    indented", replacementRange: NSRange(location: 0, length: 0))
        editor.setSelectedRange(NSRange(location: 12, length: 0))

        editor.insertNewline(nil)

        #expect(editor.string == "    indented\n    ")
    }

    @Test func ReturnOnWhitespaceOnlyLineDoesNotIndent() {
        let editor = makeEditor()
        editor.insertText("\t\t", replacementRange: NSRange(location: 0, length: 0))
        editor.setSelectedRange(NSRange(location: 2, length: 0))

        editor.insertNewline(nil)

        #expect(editor.string == "\t\t\n")
    }

    @Test func ClickingAnImagePutsTheCaretAfterIt() throws {
        let editor = makeEditor()
        editor.setNote(Note(blocks: [.image(hash: "img", width: nil), .text("\n")]))

        let range = NSRange(location: 0, length: 1)
        editor.setSelectedRange(range)

        // Simulate the focus step a mouse click performs.
        editor.setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))
        #expect(editor.selectedRange().location == 1)

        editor.deleteBackward(nil)
        #expect(editor.string == "\n")
    }
}
