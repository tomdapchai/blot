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
}
