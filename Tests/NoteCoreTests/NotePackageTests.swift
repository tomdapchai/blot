import Foundation
import Testing
@testable import NoteCore

final class NotePackageTests {
    private var root: URL!

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("blot-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private func makePackage(name: String = "Test.note") throws -> NotePackage {
        try NotePackage.create(at: root.appendingPathComponent(name))
    }

    @Test func CreateMakesPackageDirectory() throws {
        let package = try makePackage()
        #expect(FileManager.default.fileExists(atPath: package.url.path))
        #expect(package.name == "Test")
        #expect(package.url.pathExtension == "note")
    }

    @Test func LoadOfEmptyPackageReturnsEmptyNote() throws {
        let package = try makePackage()
        let loaded = try package.load()
        #expect(loaded.note.blocks == [])
        #expect(loaded.readOnly == nil)
    }

    @Test func SaveThenLoadRoundTrips() throws {
        let package = try makePackage()
        let note = Note(blocks: [.text("hello\n"), .image(hash: "x", width: 300)])
        try package.save(note)
        #expect(try package.load().note == note)
    }

    @Test func SaveWritesNoTemporaryFile() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text("a")]))
        let names = try FileManager.default.contentsOfDirectory(atPath: package.url.path)
        #expect(names.sorted() == ["assets", "content"])
    }

    @Test func SaveIsAtomicWhenDirectoryIsReadOnly() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text("original")]))
        let before = try Data(contentsOf: package.contentURL)

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: package.url.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: package.url.path)
        }

        #expect(throws: (any Error).self) {
            try package.save(Note(blocks: [.text("replacement")]))
        }
        #expect(try Data(contentsOf: package.contentURL) == before)
    }

    @Test func ShrinkGuardWritesBackup() throws {
        let package = try makePackage()
        let long = String(repeating: "a", count: 2000)
        try package.save(Note(blocks: [.text(long)]))
        try package.save(Note(blocks: [.text("tiny")]))
        #expect(FileManager.default.fileExists(atPath: package.backupURL.path))
        let backup = try Note.decoded(from: Data(contentsOf: package.backupURL))
        #expect(backup.blocks == [.text(long)])
    }

    @Test func ShrinkGuardIgnoresSmallReductions() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text(String(repeating: "a", count: 1000))]))
        try package.save(Note(blocks: [.text(String(repeating: "a", count: 900))]))
        #expect(!(FileManager.default.fileExists(atPath: package.backupURL.path)))
    }

    @Test func ShrinkGuardIgnoresShrinkBelowCharacterThreshold() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text(String(repeating: "a", count: 400))]))
        try package.save(Note(blocks: [.text("")]))
        #expect(!(FileManager.default.fileExists(atPath: package.backupURL.path)))
    }

    @Test func ShrinkGuardIgnoresBigDropThatKeepsEnoughText() throws {
        // Losing 700 characters is a big drop, but 300 of 1000 characters survive, so
        // this is an edit rather than an accidental wipe. Both conditions must hold.
        let package = try makePackage()
        try package.save(Note(blocks: [.text(String(repeating: "a", count: 1000))]))
        try package.save(Note(blocks: [.text(String(repeating: "a", count: 300))]))
        #expect(!(FileManager.default.fileExists(atPath: package.backupURL.path)))
    }

    @Test func WriteAssetIsContentAddressedAndIdempotent() throws {
        let package = try makePackage()
        let data = Data("png-bytes".utf8)
        let first = try package.writeAsset(data)
        let second = try package.writeAsset(data)
        #expect(first == second)
        #expect(try package.assetData(hash: first) == data)
        let listing = try FileManager.default.contentsOfDirectory(atPath: package.assetsURL.path)
        #expect(listing == ["\(first).png"])
    }

    @Test func SaveGarbageCollectsUnreferencedAssets() throws {
        let package = try makePackage()
        let kept = try package.writeAsset(Data("kept".utf8))
        let orphan = try package.writeAsset(Data("orphan".utf8))
        // Backdate the orphan past the grace period; a fresh one is deliberately kept.
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-NotePackage.assetGracePeriod - 3600)],
            ofItemAtPath: package.assetURL(for: orphan).path
        )
        try package.save(Note(blocks: [.text("x"), .image(hash: kept, width: nil)]))
        #expect(package.assetExists(hash: kept))
        #expect(!(package.assetExists(hash: orphan)))
    }

    @Test func FreshUnreferencedAssetsAreKept() throws {
        let package = try makePackage()
        // An asset is written before the content that references it: a save landing in
        // between file write and insertion must not collect it.
        let fresh = try package.writeAsset(Data("just-pasted".utf8))
        try package.save(Note(blocks: [.text("no images yet")]))
        #expect(package.assetExists(hash: fresh))
    }

    @Test func OldUnreferencedAssetsAreCollected() throws {
        let package = try makePackage()
        let old = try package.writeAsset(Data("forgotten".utf8))
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-NotePackage.assetGracePeriod - 3600)],
            ofItemAtPath: package.assetURL(for: old).path
        )
        try package.save(Note(blocks: [.text("no images")]))
        #expect(package.assetExists(hash: old) == false)
    }

    @Test func GCIsSkippedWhenSaveFails() throws {
        let package = try makePackage()
        let kept = try package.writeAsset(Data("kept".utf8))
        let orphan = try package.writeAsset(Data("orphan".utf8))
        // Both images are referenced by the content, so the only thing that may collect
        // `orphan` is a later save — the one that is about to fail.
        try package.save(Note(blocks: [
            .image(hash: kept, width: nil),
            .image(hash: orphan, width: nil),
        ]))

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: package.url.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: package.url.path)
        }
        #expect(throws: (any Error).self) {
            try package.save(Note(blocks: [.text("no images now")]))
        }
        #expect(package.assetExists(hash: orphan))
    }

    @Test func CorruptContentFallsBackToBackup() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text("good")]))
        try package.save(Note(blocks: [.text("good")]))
        let backupData = try Data(contentsOf: package.contentURL)
        try backupData.write(to: package.backupURL)
        try Data("{ broken".utf8).write(to: package.contentURL)

        let loaded = try package.load()
        #expect(loaded.note.blocks == [.text("good")])
        #expect(loaded.banner != nil)
    }

    @Test func RecoveredBackupCanBeSaved() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text("good")]))
        try FileManager.default.copyItem(at: package.contentURL, to: package.backupURL)
        try Data("{ broken".utf8).write(to: package.contentURL)

        let loaded = try package.load()
        #expect(loaded.note.blocks == [.text("good")])
        #expect(loaded.readOnly == nil, "a recovered backup is writable")
        #expect(FileManager.default.fileExists(
            atPath: package.url.appendingPathComponent("content.corrupt").path
        ))

        let edited = Note(blocks: [.text("edited after recovery")])
        try package.save(edited)
        #expect(try package.load().note.blocks == [.text("edited after recovery")])
    }

    @Test func UnreadableBackupOpensReadOnly() throws {
        let package = try makePackage()
        try Data("not a note".utf8).write(to: package.backupURL)

        let loaded = try package.load()
        #expect(loaded.readOnly == .corrupt)
        #expect(throws: (any Error).self) {
            try package.save(Note(blocks: [.text("must not shadow the backup")]))
        }
        #expect(!(FileManager.default.fileExists(atPath: package.contentURL.path)))
    }

    @Test func CorruptContentWithoutBackupOpensEmptyReadOnly() throws {
        let package = try makePackage()
        try Data("{ broken".utf8).write(to: package.contentURL)
        let loaded = try package.load()
        #expect(loaded.readOnly == .corrupt)
        #expect(loaded.note.blocks == [])
    }

    @Test func NewerVersionOpensReadOnly() throws {
        let package = try makePackage()
        try #"{"version":2,"blocks":[{"type":"text","text":"future"}]}"#
            .data(using: .utf8)!
            .write(to: package.contentURL)
        let loaded = try package.load()
        #expect(loaded.readOnly == .newerVersion(2))
    }

    @Test func SaveRefusesCorruptContent() throws {
        let package = try makePackage()
        let broken = Data("{ broken".utf8)
        try broken.write(to: package.contentURL)

        do {
            try package.save(Note(blocks: [.text("clobber")]))
            Issue.record("saving over corrupt content must be refused")
        } catch let NotePackageError.readOnly(reason) {
            #expect(reason == .corrupt)
        }
        #expect(try Data(contentsOf: package.contentURL) == broken)
    }

    @Test func SaveRefusesNewerVersion() throws {
        let package = try makePackage()
        let future = Data(#"{"version":2,"blocks":[{"type":"text","text":"future"}]}"#.utf8)
        try future.write(to: package.contentURL)

        do {
            try package.save(Note(blocks: [.text("clobber")]))
            Issue.record("saving over a newer version's content must be refused")
        } catch let NotePackageError.readOnly(reason) {
            #expect(reason == .newerVersion(2))
        }
        #expect(try Data(contentsOf: package.contentURL) == future)
    }

    @Test func SaveRefusesUnreadableContent() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text("keep me")]))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: package.contentURL.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: package.contentURL.path)
        }

        do {
            try package.save(Note(blocks: [.text("replacement")]))
            Issue.record("saving over unreadable content must be refused")
        } catch let NotePackageError.unreadableContent(url) {
            #expect(url.lastPathComponent == "content")
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: package.contentURL.path)
        #expect(try package.load().note.blocks == [.text("keep me")])
    }

    @Test func MissingContentRecoversFromBackup() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text("only copy")]))
        try FileManager.default.copyItem(at: package.contentURL, to: package.backupURL)
        try FileManager.default.removeItem(at: package.contentURL)

        let loaded = try package.load()
        #expect(loaded.note.blocks == [.text("only copy")])
        #expect(loaded.banner != nil)
    }

    @Test func FailedWriteLeavesNoTempFile() throws {
        let package = try makePackage()
        let original = Note(blocks: [.text("original")])
        try package.save(original)

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: package.url.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: package.url.path)
        }
        #expect(throws: (any Error).self) {
            try package.save(Note(blocks: [.text("replacement")]))
        }
        let temporary = package.url.appendingPathComponent("content.tmp")
        #expect(!(FileManager.default.fileExists(atPath: temporary.path)))
        #expect(try package.load().note == original)
    }

    @Test func RenameFailureRemovesTempFile() throws {
        // A read-only package directory stops the temp file from ever being created, so it
        // cannot exercise the cleanup path. An immutable `content` file lets the temp file
        // be written and synced but makes the rename over `content` fail, which leaves a
        // temp file that must be cleaned up.
        let package = try makePackage()
        let original = Note(blocks: [.text("original")])
        try package.save(original)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: package.contentURL.path)
        defer {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: package.contentURL.path)
        }

        #expect(throws: (any Error).self) {
            try package.save(Note(blocks: [.text("replacement")]))
        }
        #expect(!(FileManager.default.fileExists(atPath: package.url.appendingPathComponent("content.tmp").path)))
        #expect(try package.load().note == original)
    }

    @Test func ShrinkGuardAbortsSaveWhenBackupCannotBeWritten() throws {
        // Once the guard decides a backup is required, being unable to write it must abort
        // the save: a successful save here would destroy the only copy of the text.
        let package = try makePackage()
        let long = String(repeating: "a", count: 2000)
        try package.save(Note(blocks: [.text(long)]))
        try Data("locked".utf8).write(to: package.backupURL)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: package.backupURL.path)
        defer {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: package.backupURL.path)
        }

        #expect(throws: (any Error).self) {
            try package.save(Note(blocks: [.text("tiny")]))
        }
        #expect(try package.load().note.blocks == [.text(long)])
    }
}
