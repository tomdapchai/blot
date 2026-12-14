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
            if !FileManager.default.fileExists(atPath: url.path) {
                let package = try NotePackage.create(at: url)
                try package.save(Note(blocks: []))
                return package
            }
            index += 1
        }
    }

    public func open(url: URL) throws -> NotePackage {
        try NotePackage(url: url)
    }

    public static var defaultFolderURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Blot/Notes", isDirectory: true)
    }
}
