import AppKit
import NoteCore
import Testing
@testable import BlotKit

/// Closing a tab decides whether the note on disk is disposable. Getting that
/// wrong deletes a user's only copy, so both halves of the rule are pinned here:
/// an empty read-only note survives, an empty writable one does not.
@MainActor
final class CloseTabTests {
    private var root: URL!

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("blot-close-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private func packageNames() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])
            .filter { $0.hasSuffix(".note") }
            .sorted()
    }

    /// Writes a note package whose content this build cannot read, which is what
    /// makes `load()` report the note as read-only.
    private func makeUnreadableNote(named name: String) throws -> NotePackage {
        let url = root.appendingPathComponent("\(name).note")
        try FileManager.default.createDirectory(at: url.appendingPathComponent("assets"),
                                                withIntermediateDirectories: true)
        try Data("not a note".utf8).write(to: url.appendingPathComponent("content"))
        return try NotePackage(url: url)
    }

    @Test func ClosingAnEmptyReadOnlyUntitledNoteKeepsIt() throws {
        let store = NoteStore(folderURL: root)
        let controller = MainWindowController(store: store)
        // The launch tab is not the subject of this test; drop it so the read-only
        // note is the only tab and the close takes the last-tab path.
        controller.tabs.forEach { $0.teardown() }

        let package = try makeUnreadableNote(named: "Untitled 2")
        let tab = TabController(package: package, fontSize: 13, readOnly: false)
        tab.load()
        #expect(tab.readOnly, "an unreadable note opens read-only")
        #expect(tab.textView.string.isEmpty, "and it looks empty")
        #expect(tab.title.hasPrefix("Untitled"), "with an untitled name")

        controller.tabs = [tab]
        controller.currentIndex = 0
        controller.closeCurrentTab()

        #expect(FileManager.default.fileExists(atPath: package.url.path),
                "the only copy of an unreadable note is not deleted")
        #expect(controller.tabs.count == 1, "the window still has a tab")
        #expect(controller.tabs.first?.title != "Untitled 2", "and it is not the closed note")
    }

    @Test func CloseRefusesWhenSaveFails() throws {
        let store = NoteStore(folderURL: root)
        let controller = MainWindowController(store: store)
        let tab = controller.tabs[0]
        let package = tab.package

        // The note loaded fine, then the content on disk became unreadable, so the
        // pending edit cannot be saved.
        try Data("not a note".utf8).write(to: package.contentURL)
        tab.textView.string = "unsaved words"
        tab.editorTextDidChange(tab.textView)

        controller.closeCurrentTab()

        #expect(tab.flush() == false, "the pending edit is still unsaved")
        #expect(controller.tabs.count == 1)
        #expect(controller.tabs[0] === tab, "the tab stays open")
        #expect(FileManager.default.fileExists(atPath: package.url.path),
                "the note stays on disk")
    }

    @Test func ClosingAnEmptyWritableUntitledNoteDeletesIt() throws {
        let store = NoteStore(folderURL: root)
        let controller = MainWindowController(store: store)
        #expect(controller.tabs.count == 1, "launch opens one untitled note")
        let package = controller.tabs[0].package
        #expect(!controller.tabs[0].readOnly)
        #expect(controller.tabs[0].textView.string.isEmpty)
        #expect(packageNames() == ["Untitled.note"])

        controller.closeCurrentTab()

        #expect(!FileManager.default.fileExists(atPath: package.url.path),
                "an empty writable untitled note is removed with its tab")
        #expect(packageNames() == ["Untitled 2.note"], "only its replacement is left")
        #expect(controller.tabs.count == 1)
    }
}
