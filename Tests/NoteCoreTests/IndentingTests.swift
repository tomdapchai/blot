import Foundation
import Testing
@testable import NoteCore

final class IndentingTests {
    @Test func IndentSingleLineAtCaret() {
        let result = Indenting.indent("hello", selection: NSRange(location: 2, length: 0))
        #expect(result.text == "\thello")
        #expect(result.selection == NSRange(location: 3, length: 0))
    }

    @Test func IndentMultipleSelectedLines() {
        let text = "one\ntwo\nthree"
        let result = Indenting.indent(text, selection: NSRange(location: 1, length: 7))
        #expect(result.text == "\tone\n\ttwo\nthree")
        // Original range [1, 8) maps to [2, 10) after two tabs are inserted.
        #expect(result.selection == NSRange(location: 2, length: 8))
    }

    @Test func IndentDoesNotAffectLineAfterSelectionEndsAtLineStart() {
        let text = "one\ntwo"
        let result = Indenting.indent(text, selection: NSRange(location: 0, length: 4))
        #expect(result.text == "\tone\ntwo")
    }

    @Test func OutdentRemovesLeadingTab() {
        let result = Indenting.outdent("\thello", selection: NSRange(location: 2, length: 0))
        #expect(result.text == "hello")
        #expect(result.selection == NSRange(location: 1, length: 0))
    }

    @Test func OutdentRemovesUpToFourLeadingSpaces() {
        let result = Indenting.outdent("    hello", selection: NSRange(location: 6, length: 0))
        #expect(result.text == "hello")
        #expect(result.selection == NSRange(location: 2, length: 0))
    }

    @Test func OutdentOnUnindentedLineIsNoOp() {
        let input = "hello"
        let result = Indenting.outdent(input, selection: NSRange(location: 2, length: 0))
        #expect(result.text == input)
        #expect(result.selection == NSRange(location: 2, length: 0))
    }

    @Test func OutdentMultipleLines() {
        let text = "\ta\n\tb\nc"
        let result = Indenting.outdent(text, selection: NSRange(location: 0, length: 6))
        #expect(result.text == "a\nb\nc")
    }

    @Test func IndentEmptyText() {
        let result = Indenting.indent("", selection: NSRange(location: 0, length: 0))
        #expect(result.text == "\t")
        #expect(result.selection == NSRange(location: 1, length: 0))
    }

    @Test func OutdentKeepsNonSpaceIndentationIntact() {
        // A line starting with a tab followed by spaces loses only the tab.
        let result = Indenting.outdent("\t  x", selection: NSRange(location: 3, length: 0))
        #expect(result.text == "  x")
    }

    // MARK: - Change lists for in-place application

    @Test func IndentReportsOneInsertionPerLine() {
        let result = Indenting.indent("a\nb", selection: NSRange(location: 0, length: 3))
        #expect(result.changes == [
            IndentChange(location: 0, removedLength: 0, inserted: "\t"),
            IndentChange(location: 2, removedLength: 0, inserted: "\t"),
        ])
    }

    @Test func OutdentReportsOneRemovalPerIndentedLine() {
        let result = Indenting.outdent("\ta\n\tb\nc", selection: NSRange(location: 0, length: 6))
        #expect(result.text == "a\nb\nc")
        #expect(result.changes == [
            IndentChange(location: 0, removedLength: 1, inserted: ""),
            IndentChange(location: 3, removedLength: 1, inserted: ""),
        ])
    }

    @Test func ChangesReproduceTheNewTextExactly() {
        let cases: [(String, NSRange)] = [
            ("hello", NSRange(location: 2, length: 0)),
            ("one\ntwo\nthree", NSRange(location: 1, length: 7)),
            ("\ta\n\tb\nc", NSRange(location: 0, length: 6)),
            ("hello", NSRange(location: 0, length: 5)),
            ("", NSRange(location: 0, length: 0)),
        ]

        for (text, selection) in cases {
            for edit in [Indenting.indent(text, selection: selection),
                         Indenting.outdent(text, selection: selection)] {
                var replay = text as NSString
                for change in edit.changes.sorted(by: { $0.location > $1.location }) {
                    replay = replay.replacingCharacters(
                        in: NSRange(location: change.location, length: change.removedLength),
                        with: change.inserted
                    ) as NSString
                }
                #expect(replay as String == edit.text)
                #expect(edit.selection.location + edit.selection.length
                        <= (edit.text as NSString).length)
            }
        }
    }

    // MARK: - Added beyond the brief

    @Test func IndentKeepsUTF16OffsetsAcrossEmoji() {
        // "😀x\ny" is 5 UTF-16 units: 0-1 emoji, 2 "x", 3 newline, 4 "y".
        // A scalar-based mapping would place the selection one unit off.
        let text = "😀x\ny"
        let result = Indenting.indent(text, selection: NSRange(location: 3, length: 2))
        #expect(result.text == "\t😀x\n\ty")
        // Original [3, 5) covered "\ny"; it is [4, 7) after two tabs.
        #expect(result.selection == NSRange(location: 4, length: 3))
    }

    @Test func OutdentShortensSelectionForEveryRemovedCharacter() {
        let text = "\ta\n\tb\nc"
        let result = Indenting.outdent(text, selection: NSRange(location: 0, length: 6))
        #expect(result.text == "a\nb\nc")
        // Original [0, 6) ended just before "c"; both tabs it spanned are gone,
        // so the range closes up to [0, 4) and stays inside the new text.
        #expect(result.selection == NSRange(location: 0, length: 4))
    }
}
