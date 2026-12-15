import Foundation

public enum ReadOnlyReason: Equatable, Sendable {
    case newerVersion(Int)
    case corrupt
}

public struct LoadedNote: Sendable {
    public var note: Note
    public var readOnly: ReadOnlyReason?
    public var banner: String?

    public init(note: Note, readOnly: ReadOnlyReason? = nil, banner: String? = nil) {
        self.note = note
        self.readOnly = readOnly
        self.banner = banner
    }
}

public enum NotePackageError: Error {
    case notADirectory(URL)
    case assetMissing(String)
    case readOnly(ReadOnlyReason)
    case unreadableContent(URL)
}

public struct NotePackage: Sendable {
    public let url: URL

    public init(url: URL) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw NotePackageError.notADirectory(url)
        }
        self.url = url
    }

    public static func create(at url: URL) throws -> NotePackage {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: url.appendingPathComponent("assets"),
            withIntermediateDirectories: true
        )
        return try NotePackage(url: url)
    }

    public var name: String {
        url.deletingPathExtension().lastPathComponent
    }

    public var contentURL: URL { url.appendingPathComponent("content") }
    public var backupURL: URL { url.appendingPathComponent("content.bak") }
    public var assetsURL: URL { url.appendingPathComponent("assets") }

    public func assetExists(hash: String) -> Bool {
        FileManager.default.fileExists(atPath: assetURL(for: hash).path)
    }

    public func assetURL(for hash: String) -> URL {
        let name = Assets.existingFileName(for: hash, in: assetsURL)
            ?? Assets.fileName(for: hash)
        return assetsURL.appendingPathComponent(name)
    }

    // MARK: - Load

    public func load() throws -> LoadedNote {
        // A package with no content file yet is either a brand-new note or one whose
        // content went missing. The backup, if any, is the only copy of the note left.
        guard FileManager.default.fileExists(atPath: contentURL.path) else {
            if FileManager.default.fileExists(atPath: backupURL.path) {
                if let backup = try? Data(contentsOf: backupURL),
                   let note = try? Note.decoded(from: backup) {
                    return LoadedNote(
                        note: note,
                        banner: "The note file was missing; the last backup was loaded."
                    )
                }
                return LoadedNote(
                    note: Note(blocks: []),
                    readOnly: .corrupt,
                    banner: "A backup exists but could not be read; this note will not be modified."
                )
            }
            return LoadedNote(note: Note(blocks: []))
        }
        // An unreadable content file is treated exactly like a corrupt one: the note is
        // never written back over it.
        guard let data = try? Data(contentsOf: contentURL) else {
            return corruptNote()
        }
        do {
            return LoadedNote(note: try Note.decoded(from: data))
        } catch NoteDecodeError.newerVersion(let version) {
            let salvaged = (try? Note.decodedIgnoringVersion(from: data)) ?? Note(blocks: [])
            return LoadedNote(
                note: salvaged,
                readOnly: .newerVersion(version),
                banner: "This note was written by a newer version of Blot."
            )
        } catch {
            return corruptNote()
        }
    }

    private func corruptNote() -> LoadedNote {
        if let backup = try? Data(contentsOf: backupURL),
           let note = try? Note.decoded(from: backup) {
            if quarantineCorruptContent() {
                return LoadedNote(
                    note: note,
                    banner: "The note was damaged; the last backup was loaded and the damaged file was kept as content.corrupt."
                )
            }
            return LoadedNote(
                note: note,
                readOnly: .corrupt,
                banner: "The note was damaged; the last backup was loaded."
            )
        }
        return LoadedNote(
            note: Note(blocks: []),
            readOnly: .corrupt,
            banner: "This note could not be read. It will not be modified."
        )
    }

    /// Moves the damaged `content` aside so the recovered backup can be saved.
    /// Returns false if the move fails, in which case the note must stay read-only.
    private func quarantineCorruptContent() -> Bool {
        let corrupt = url.appendingPathComponent("content.corrupt")
        guard FileManager.default.fileExists(atPath: contentURL.path) else { return true }
        try? FileManager.default.removeItem(at: corrupt)
        do {
            try FileManager.default.moveItem(at: contentURL, to: corrupt)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Save

    public func save(_ note: Note) throws {
        // Read-only is enforced here, from what is on disk right now, not from whatever a
        // caller remembers loading: saving over a corrupt or future-version note would
        // destroy the only copy of it.
        try ensureNotReadOnlyOnDisk()

        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: assetsURL, withIntermediateDirectories: true)

        try writeShrinkBackupIfNeeded(for: note)
        let data = try note.encoded()
        try atomicWrite(data, to: contentURL)
        // Only reachable once the new content is on disk: a failed save leaves the
        // images it never wrote into a note untouched.
        try garbageCollectAssets(referenced: Set(note.imageHashes))
    }

    /// Refuses to write over a `content` file this build cannot read. A missing file is a
    /// new note and may be saved; a file that exists but cannot be read is not missing, and
    /// overwriting it would destroy the only copy of the note.
    private func ensureNotReadOnlyOnDisk() throws {
        guard FileManager.default.fileExists(atPath: contentURL.path) else {
            // A missing content with a backup that cannot be read: writing now would
            // shadow the only remaining copy of the note with an empty file.
            if FileManager.default.fileExists(atPath: backupURL.path) {
                guard let backup = try? Data(contentsOf: backupURL),
                      (try? Note.decoded(from: backup)) != nil else {
                    throw NotePackageError.readOnly(.corrupt)
                }
            }
            return
        }

        let existing: Data
        do {
            existing = try Data(contentsOf: contentURL)
        } catch {
            throw NotePackageError.unreadableContent(contentURL)
        }

        do {
            _ = try Note.decoded(from: existing)
        } catch NoteDecodeError.newerVersion(let version) {
            throw NotePackageError.readOnly(.newerVersion(version))
        } catch {
            throw NotePackageError.readOnly(.corrupt)
        }
    }

    /// Keeps one copy of the previous content when the note is about to lose most of its
    /// text, so an accidental select-all-delete is recoverable.
    private func writeShrinkBackupIfNeeded(for note: Note) throws {
        guard let previousData = try? Data(contentsOf: contentURL),
              let previous = try? Note.decoded(from: previousData) else {
            return
        }
        let before = previous.textLength
        let after = note.textLength
        let shrunkByMoreThan80Percent = Double(after) < Double(before) * 0.2
        guard shrunkByMoreThan80Percent, before - after > 500 else { return }
        // The guard has decided a backup is required, so failing to write it must abort
        // the save: the user's text would be unrecoverable otherwise.
        if FileManager.default.fileExists(atPath: backupURL.path) {
            try FileManager.default.removeItem(at: backupURL)
        }
        try FileManager.default.copyItem(at: contentURL, to: backupURL)
    }

    /// Writes `destination.tmp`, forces it to disk, then renames it over `destination`.
    /// A failure at any point leaves the previous `destination` in place and removes the
    /// temporary file rather than leaving it behind.
    private func atomicWrite(_ data: Data, to destination: URL) throws {
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(destination.lastPathComponent + ".tmp")
        try? FileManager.default.removeItem(at: temporary)
        do {
            try data.write(to: temporary)

            let handle = try FileHandle(forWritingTo: temporary)
            try handle.synchronize()
            try handle.close()

            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
            } else {
                try FileManager.default.moveItem(at: temporary, to: destination)
            }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    /// Assets written in the last day are never collected: an asset is created
    /// before the note content that references it, and undo can un-reference it
    /// temporarily. Collecting them immediately would delete live images.
    static let assetGracePeriod: TimeInterval = 60 * 60 * 24

    private func garbageCollectAssets(referenced: Set<String>) throws {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: assetsURL.path)) ?? []
        let cutoff = Date().addingTimeInterval(-NotePackage.assetGracePeriod)

        for name in names {
            let hash = (name as NSString).deletingPathExtension
            guard !referenced.contains(hash) else { continue }

            let url = assetsURL.appendingPathComponent(name)
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate) ?? Date()
            guard modified < cutoff else { continue }

            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Assets

    @discardableResult
    public func writeAsset(_ data: Data) throws -> String {
        try FileManager.default.createDirectory(at: assetsURL, withIntermediateDirectories: true)
        let hash = Assets.hash(of: data)
        let fileExtension = Assets.fileExtension(for: data) ?? "png"
        let destination = assetsURL.appendingPathComponent(
            Assets.fileName(for: hash, fileExtension: fileExtension)
        )
        if !FileManager.default.fileExists(atPath: destination.path) {
            try atomicWrite(data, to: destination)
        }
        return hash
    }

    public func assetData(hash: String) throws -> Data {
        let url = assetURL(for: hash)
        guard let data = try? Data(contentsOf: url) else {
            throw NotePackageError.assetMissing(hash)
        }
        return data
    }
}
