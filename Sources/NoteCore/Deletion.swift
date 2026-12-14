import Foundation

public protocol TrashMoving {
    /// Moves the item to the Trash. Returns the new URL when the system reports
    /// one, or nil when the move succeeded but the destination is unknown.
    func moveToTrash(_ url: URL) throws -> URL?
}

public struct SystemTrash: TrashMoving {
    public init() {}

    public func moveToTrash(_ url: URL) throws -> URL? {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        return resulting as URL?
    }
}

public enum Deletion {
    /// Moves `url` to the system Trash. On failure the original stays exactly
    /// where it was and the error is propagated; there is no fallback delete.
    @discardableResult
    public static func delete(contentsOf url: URL, using mover: TrashMoving = SystemTrash()) throws -> URL? {
        try mover.moveToTrash(url)
    }
}
