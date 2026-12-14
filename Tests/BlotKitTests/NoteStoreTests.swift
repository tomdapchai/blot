import Foundation
import NoteCore
import Testing
@testable import BlotKit

final class NoteStoreTests {
    private var root: URL!

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("blot-store-\(UUID().uuidString)")
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func EnsureFolderCreatesDirectory() throws {
        let store = NoteStore(folderURL: root)
        try store.ensureFolder()
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)
    }

    @Test func CreateUntitledNumbersCollisions() throws {
        let store = NoteStore(folderURL: root)
        try store.ensureFolder()
        let first = try store.createUntitled()
        let second = try store.createUntitled()
        let third = try store.createUntitled()
        #expect(first.name == "Untitled")
        #expect(second.name == "Untitled 2")
        #expect(third.name == "Untitled 3")
    }

    @Test func CreateUntitledWritesAnEmptyReadableNote() throws {
        let store = NoteStore(folderURL: root)
        try store.ensureFolder()
        let package = try store.createUntitled()
        #expect(try package.load().note.blocks == [])
    }

    @Test func OpenRejectsNonPackage() throws {
        let store = NoteStore(folderURL: root)
        try store.ensureFolder()
        let file = root.appendingPathComponent("plain.note")
        try Data("x".utf8).write(to: file)
        #expect(throws: (any Error).self) {
            try store.open(url: file)
        }
    }
}
