import AppKit
import NoteCore
import Testing
@testable import BlotKit

@MainActor
final class SaveTests {
    private var root: URL!

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("blot-save-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func FirstSaveMovesUntitledNoteToChosenDestination() throws {
        let notes = root.appendingPathComponent("Notes")
        let store = NoteStore(folderURL: notes)
        let controller = MainWindowController(store: store)
        let tab = controller.tabs[0]
        #expect(tab.isUntitled)
        #expect(tab.displayTitle == "Untitled *")
        let oldURL = tab.package.url
        tab.textView.insertText("saved text", replacementRange: NSRange(location: 0, length: 0))
        #expect(tab.isDirty)
        #expect(tab.displayTitle == "Untitled *")

        let destination = root.appendingPathComponent("My Note.note")
        #expect(controller.saveTab(tab, to: destination))

        #expect(tab.isUntitled == false)
        #expect(!(tab.isDirty))
        #expect(tab.displayTitle == "My Note")
        #expect(tab.package.url == destination)
        #expect(controller.tabs[0] === tab)
        #expect(!FileManager.default.fileExists(atPath: oldURL.path))
        #expect(FileManager.default.fileExists(atPath: destination.path))
        #expect(try NotePackage(url: destination).load().note.blocks == [.text("saved text")])
        #expect(controller.window?.title == "My Note")

        // Later saves write to the chosen destination, not the old scratch file.
        tab.textView.insertText("edited text", replacementRange: NSRange(location: 0, length: tab.textView.string.utf16.count))
        #expect(tab.isDirty)
        #expect(tab.displayTitle == "My Note *")
        #expect(tab.flush())
        #expect(!(tab.isDirty))
        #expect(tab.displayTitle == "My Note")
        #expect(try NotePackage(url: destination).load().note.blocks == [.text("edited text")])
        #expect(try NotePackage(url: destination).load().note.textLength == 11)
    }

    @Test func SaveAsOnSavedNoteCopiesAndSwitchesToTheNewPackage() throws {
        let store = NoteStore(folderURL: root.appendingPathComponent("Notes"))
        let controller = MainWindowController(store: store)
        let tab = controller.tabs[0]
        let first = root.appendingPathComponent("First.note")
        tab.textView.insertText("original", replacementRange: NSRange(location: 0, length: 0))
        #expect(controller.saveTab(tab, to: first))

        let second = root.appendingPathComponent("Second.note")
        #expect(controller.saveTab(tab, to: second))

        #expect(tab.isUntitled == false)
        #expect(tab.package.url == second)
        #expect(FileManager.default.fileExists(atPath: first.path), "Save As leaves the original")
        #expect(try NotePackage(url: first).load().note.blocks == [.text("original")])
        #expect(try NotePackage(url: second).load().note.blocks == [.text("original")])
        #expect(controller.window?.title == "Second")
    }

    @Test func CaptureStateCarriesUntitledFlag() throws {
        let store = NoteStore(folderURL: root.appendingPathComponent("Notes"))
        let controller = MainWindowController(store: store)
        let tab = controller.tabs[0]
        #expect(tab.captureState().isUntitled == true)

        let destination = root.appendingPathComponent("Named.note")
        #expect(controller.saveTab(tab, to: destination))
        #expect(tab.captureState().isUntitled == false)
    }
}
