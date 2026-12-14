import Foundation
import NoteCore

public final class NoteStore {
    public private(set) var folderURL: URL

    public init(folderURL: URL) {
        self.folderURL = folderURL
    }

    public func ensureFolder() throws {
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
    }

    public func createUntitled() throws -> NotePackage {
        try ensureFolder()

        var index = 1
        while true {
            let name = index == 1 ? "Untitled" : "Untitled \(index)"
            let url = folderURL.appendingPathComponent("\(name).note")

            do {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            } catch let error as NSError where error.domain == NSCocoaErrorDomain
                && error.code == NSFileWriteFileExistsError {
                index += 1
                continue
            }

            try FileManager.default.createDirectory(
                at: url.appendingPathComponent("assets"),
                withIntermediateDirectories: true
            )
            let package = try NotePackage(url: url)
            try package.save(Note(blocks: []))
            return package
        }
    }

    public func open(url: URL) throws -> NotePackage {
        try NotePackage(url: url)
    }

    public static var defaultFolderURL: URL {
        if let override = ProcessInfo.processInfo.environment["BLOT_SUPPORT_DIR"] {
            return URL(fileURLWithPath: override, isDirectory: true)
                .appendingPathComponent("Notes", isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Blot/Notes", isDirectory: true)
    }
}
