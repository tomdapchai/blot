import Foundation
import Testing
@testable import NoteCore

private struct FakeTrash: TrashMoving {
    let destination: URL
    func moveToTrash(_ url: URL) throws -> URL? {
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

private struct FailingTrash: TrashMoving {
    struct Failure: Error {}
    func moveToTrash(_ url: URL) throws -> URL? { throw Failure() }
}

private struct MutatingThenFailingTrash: TrashMoving {
    struct Failure: Error {}
    func moveToTrash(_ url: URL) throws -> URL? {
        try Data("junk".utf8).write(to: url.appendingPathComponent("scratch"))
        throw Failure()
    }
}

final class DeletionTests {
    private var root: URL!

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("blot-delete-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func DeleteMovesPackageWithoutCopying() throws {
        let package = try NotePackage.create(at: root.appendingPathComponent("Note.note"))
        try package.save(Note(blocks: [.text("hello")]))

        let trash = root.appendingPathComponent("trashed/Note.note")
        try FileManager.default.createDirectory(
            at: trash.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let result = try Deletion.delete(contentsOf: package.url, using: FakeTrash(destination: trash))
        #expect(result == trash)
        #expect(!(FileManager.default.fileExists(atPath: package.url.path)))
        #expect(FileManager.default.fileExists(atPath: trash.path))
    }

    @Test func FailedDeleteLeavesPackageInPlace() throws {
        let package = try NotePackage.create(at: root.appendingPathComponent("Note.note"))
        try package.save(Note(blocks: [.text("hello")]))

        #expect(throws: FailingTrash.Failure.self) {
            try Deletion.delete(contentsOf: package.url, using: FailingTrash())
        }
        #expect(FileManager.default.fileExists(atPath: package.url.path))
        #expect(try package.load().note.blocks == [.text("hello")])
    }

    /// A mover that leaves debris behind and then fails must not have that debris
    /// cleaned up by `Deletion`: it only forwards, so nothing is deleted or repaired
    /// behind the caller's back.
    @Test func FailedDeleteNeitherCleansUpNorCorrupts() throws {
        let package = try NotePackage.create(at: root.appendingPathComponent("Note.note"))
        try package.save(Note(blocks: [.text("hello")]))

        #expect(throws: MutatingThenFailingTrash.Failure.self) {
            try Deletion.delete(contentsOf: package.url, using: MutatingThenFailingTrash())
        }
        #expect(FileManager.default.fileExists(atPath: package.url.appendingPathComponent("scratch").path))
        #expect(try package.load().note.blocks == [.text("hello")])
    }

    @Test func SystemTrashReportsResultingURL() throws {
        let file = root.appendingPathComponent("throwaway-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: file)
        let moved = try SystemTrash().moveToTrash(file)
        #expect(!(FileManager.default.fileExists(atPath: file.path)))
        #expect(try #require(moved).path.contains(".Trash"))
    }
}
