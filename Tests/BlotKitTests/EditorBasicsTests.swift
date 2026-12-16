import AppKit
import NoteCore
import Testing
@testable import BlotKit

@MainActor
final class EditorBasicsTests {
    private func makeEditor(text: String) -> EditorTextView {
        let editor = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        editor.textContainer?.containerSize = NSSize(width: 532, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainer?.widthTracksTextView = true
        editor.setFrameSize(NSSize(width: 600, height: 400))
        editor.setNote(Note(blocks: [.text(text)]))
        editor.layoutSubtreeIfNeeded()
        return editor
    }

    @Test func CurrentLineHighlightFollowsCaret() throws {
        let editor = makeEditor(text: "one\ntwo\nthree")
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        let first = try #require(editor.currentLineHighlightRect())
        editor.setSelectedRange(NSRange(location: 4, length: 0))
        let second = try #require(editor.currentLineHighlightRect())
        editor.setSelectedRange(NSRange(location: 8, length: 0))
        let third = try #require(editor.currentLineHighlightRect())

        #expect(second.minY > first.minY)
        #expect(third.minY > second.minY)
        #expect(abs(first.height - second.height) < 0.5)
        #expect(third.minY > first.maxY)
        // The band starts after the gutter and runs to the right edge.
        #expect(first.minX == editor.gutterWidth)
        #expect(abs(first.maxX - editor.bounds.width) < 0.01)
    }

    @Test func CurrentLineHighlightCoversAllWrappedRowsOfTheLine() throws {
        let editor = makeEditor(text: "first\n" + String(repeating: "word ", count: 80) + "\nlast")
        editor.setSelectedRange(NSRange(location: 3, length: 0))
        let short = try #require(editor.currentLineHighlightRect())
        editor.setSelectedRange(NSRange(location: 10, length: 0))
        let wrapped = try #require(editor.currentLineHighlightRect())
        #expect(wrapped.height > short.height * 2)
        #expect(wrapped.minY >= short.maxY - 0.5)
        #expect(abs(wrapped.maxX - editor.bounds.width) < 0.01)
    }

    @Test func CurrentLineHighlightAppearsOnTrailingEmptyLine() throws {
        let editor = makeEditor(text: "one\n")
        editor.setSelectedRange(NSRange(location: 4, length: 0))
        let first = try #require(editor.currentLineHighlightRect())
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        let lineOne = try #require(editor.currentLineHighlightRect())
        #expect(first.minY >= lineOne.maxY - 0.5)
        #expect(first.height > 0)
    }

    @Test func EditorPaddingIsAsymmetricAndBalanced() throws {
        let editor = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        editor.setFrameSize(NSSize(width: 700, height: 400))
        let origin = editor.textContainerOrigin
        #expect(origin.x == editor.gutterWidth + Theme.textLeftPadding)
        let containerWidth = try #require(editor.textContainer?.containerSize.width)
        let rightEdge = origin.x + containerWidth
        #expect(abs(rightEdge - (editor.bounds.width - Theme.textRightPadding)) < 0.5)
        // The highlight spans from the gutter separator all the way to the edge.
        editor.setNote(Note(blocks: [.text("hello")]))
        let highlight = try #require(editor.currentLineHighlightRect())
        #expect(highlight.minX == editor.gutterWidth)
        #expect(abs(highlight.maxX - editor.bounds.width) < 0.5)
    }

    @Test func CurrentLineHighlightOnEmptyDocument() throws {
        let editor = makeEditor(text: "")
        let rect = try #require(editor.currentLineHighlightRect())
        #expect(rect.height > 0)
        #expect(rect.width > 0)
    }

    @Test func PerTabUndoManagerRevertsOnlyItsOwnTab() {
        func makeUndoEditor() -> EditorTextView {
            let editor = EditorTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
            editor.customUndoManager = UndoManager()
            editor.customUndoManager?.groupsByEvent = false
            return editor
        }
        let a = makeUndoEditor()
        let b = makeUndoEditor()
        a.undoManager?.beginUndoGrouping()
        a.insertText("aaa", replacementRange: NSRange(location: 0, length: 0))
        a.undoManager?.endUndoGrouping()
        b.undoManager?.beginUndoGrouping()
        b.insertText("bbb", replacementRange: NSRange(location: 0, length: 0))
        b.undoManager?.endUndoGrouping()
        b.undoManager?.undo()
        #expect(a.string == "aaa")
        #expect(b.string == "")
    }

    @Test func TabStripKeepsSelectedTabVisibleWhenOverflowing() {
        let strip = TabStripView(frame: NSRect(x: 0, y: 0, width: 300, height: 28))
        let titles = (1...30).map { "Note \($0)" }
        strip.update(titles: titles, selectedIndex: 29)
        let selected = strip.tabRect(29)
        #expect(selected.minX >= 0)
        #expect(selected.maxX <= strip.bounds.width - 28 + 0.5)
        strip.update(titles: titles, selectedIndex: 0)
        let first = strip.tabRect(0)
        #expect(first.minX >= -0.5)
        #expect(first.maxX <= strip.bounds.width - 28 + 0.5)
    }

    @Test func ThemeSupportsFontFamiliesAndFallsBack() throws {
        let family = try #require(
            NSFontManager.shared.availableFontFamilies.first {
                NSFontManager.shared.font(withFamily: $0, traits: [], weight: 5, size: 13) != nil
            }
        )
        let chosen = Theme.editorFont(size: 13, family: family, monospaced: false)
        #expect(chosen.pointSize == 13)
        #expect(chosen.familyName == family)
        let fallback = Theme.editorFont(size: 13, family: "NoSuchBlotFontFamily", monospaced: true)
        #expect(fallback.fontName == Theme.editorFont(size: 13, monospaced: true).fontName)
    }

    @Test func CompletionListHugsItsItems() {
        let font = Theme.editorFont(size: 13, monospaced: true)
        let short = CompletionListView.size(for: ["bank"], font: font)
        let long = CompletionListView.size(for: ["bandwagon"], font: font)
        #expect(short.width < long.width)
        #expect(short.width < 100)
        #expect(long.width <= 340)
        #expect(short.height == CompletionListView.rowHeight(for: font) + 2)
    }

    @Test func ScrollWheelAppliesSpeedMultiplier() throws {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let editor = EditorTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 4000))
        scroll.documentView = editor
        let lines = (1...300).map { "line \($0)" }.joined(separator: "\n")
        editor.setNote(Note(blocks: [.text(lines)]))
        editor.frame = NSRect(x: 0, y: 0, width: 400, height: 4000)
        editor.layoutSubtreeIfNeeded()
        let clip = scroll.contentView
        clip.scroll(to: .zero)
        scroll.reflectScrolledClipView(clip)
        let startY = clip.bounds.origin.y

        guard let cg = CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -10, wheel2: 0, wheel3: 0
        ), let event = NSEvent(cgEvent: cg) else {
            Issue.record("could not synthesize scroll event")
            return
        }

        editor.scrollSpeedOverride = 2.0
        editor.scrollWheel(with: event)
        #expect(abs(clip.bounds.origin.y - (startY + 20)) < 0.01)

        clip.scroll(to: NSPoint(x: 0, y: startY))
        scroll.reflectScrolledClipView(clip)
        editor.scrollSpeedOverride = 1.0
        editor.scrollWheel(with: event)
        #expect(abs(clip.bounds.origin.y - (startY + 10)) < 0.01)
    }
}
