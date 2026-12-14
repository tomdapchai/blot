import AppKit
import NoteCore
import Testing
@testable import BlotKit

/// A rename must never tear down the open tab before the package has actually
/// moved on disk: a failed move has to leave the note open under its old name.
@MainActor
final class RenameTabTests {
    private var root: URL!

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("blot-rename-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func RenameOntoExistingNameKeepsTheTab() throws {
        let store = NoteStore(folderURL: root)
        let controller = MainWindowController(store: store)
        let tab = controller.tabs[0]
        let oldURL = tab.package.url

        let taken = try NotePackage.create(at: root.appendingPathComponent("Taken.note"))
        try taken.save(Note(blocks: [.text("other")]))

        #expect(controller.renameTab(at: 0, to: "Taken") == false)
        #expect(controller.tabs.count == 1)
        #expect(controller.tabs[0] === tab, "the tab stays open")
        #expect(tab.package.url == oldURL, "and keeps its old package path")
        #expect(FileManager.default.fileExists(atPath: oldURL.path))
    }

    @Test func FailedMoveKeepsTheTab() throws {
        let store = NoteStore(folderURL: root)
        let controller = MainWindowController(store: store)
        let tab = controller.tabs[0]
        let oldURL = tab.package.url

        // An unwritable notes folder makes moveItem fail after the destination
        // check has already passed.
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o555], ofItemAtPath: root.path
        )
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755], ofItemAtPath: root.path
            )
        }

        #expect(controller.renameTab(at: 0, to: "Moved") == false)
        #expect(controller.tabs.count == 1)
        #expect(controller.tabs[0] === tab, "the tab stays open after a failed move")
        #expect(tab.package.url == oldURL)
        #expect(FileManager.default.fileExists(atPath: oldURL.path))
    }

    @Test func SuccessfulRenameRepointsTheTab() throws {
        let store = NoteStore(folderURL: root)
        let controller = MainWindowController(store: store)
        let oldURL = controller.tabs[0].package.url

        #expect(controller.renameTab(at: 0, to: "Renamed") == true)
        let renamedURL = root.appendingPathComponent("Renamed.note")
        #expect(controller.tabs.count == 1)
        #expect(controller.tabs[0].package.url == renamedURL)
        #expect(FileManager.default.fileExists(atPath: renamedURL.path))
        #expect(!(FileManager.default.fileExists(atPath: oldURL.path)))
    }

    /// The move succeeds, then reopening fails because the package has no
    /// content. The torn-down old tab must not be left behind: the window gets
    /// a fresh usable tab, and the dead controller is gone.
    @Test func ReopenFailureDropsTheDeadTab() throws {
        let store = NoteStore(folderURL: root)
        let controller = MainWindowController(store: store)
        controller.tabs.forEach { $0.teardown() }

        let package = try NotePackage.create(at: root.appendingPathComponent("Empty.note"))
        let tab = TabController(package: package, fontSize: 13, readOnly: false)
        tab.load()
        controller.tabs = [tab]
        controller.currentIndex = 0
        let oldURL = package.url

        #expect(controller.renameTab(at: 0, to: "Renamed") == false)
        let renamedURL = root.appendingPathComponent("Renamed.note")
        #expect(FileManager.default.fileExists(atPath: renamedURL.path),
                "the package was moved before reopening failed")

        #expect(!controller.tabs.contains { $0.package.url == oldURL },
                "no torn-down controller pointing at the old path remains")
        #expect(controller.tabs.count == 1, "the window still has a tab")
        #expect(controller.tabs[0] !== tab)
        #expect(!controller.tabs[0].readOnly)
        #expect(FileManager.default.fileExists(atPath: controller.tabs[0].package.contentURL.path),
                "the replacement tab is usable")
    }
}
