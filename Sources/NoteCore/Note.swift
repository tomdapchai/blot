import Foundation

public enum Block: Equatable, Sendable {
    case text(String)
    case image(hash: String, width: Double?)
}

public enum NoteDecodeError: Error, Equatable {
    case newerVersion(Int)
    case malformed(String)
}

public struct Note: Equatable, Sendable {
    public static let currentVersion = 1
    public var blocks: [Block]

    public init(blocks: [Block]) {
        self.blocks = blocks
    }

    public var textLength: Int {
        blocks.reduce(0) { total, block in
            if case .text(let value) = block { return total + value.count }
            return total
        }
    }

    public var imageHashes: [String] {
        blocks.compactMap { block in
            if case .image(let hash, _) = block { return hash }
            return nil
        }
    }
}

// MARK: - Wire format

// Read before anything else: the version lives at the top level, and it must be judged before
// the blocks are interpreted, because a newer note may use block shapes this build cannot parse.
private struct VersionProbe: Decodable {
    let version: Int
}

private struct WireNote: Codable {
    var version: Int
    var blocks: [WireBlock]
}

private enum WireBlock: Codable {
    case text(String)
    case image(hash: String, width: Double?)

    private enum CodingKeys: String, CodingKey {
        case type, text, hash, width
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "text":
            self = .text(try container.decode(String.self, forKey: .text))
        case "image":
            self = .image(
                hash: try container.decode(String.self, forKey: .hash),
                width: try container.decodeIfPresent(Double.self, forKey: .width)
            )
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "unknown block type \(type)"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let value):
            try container.encode("text", forKey: .type)
            try container.encode(value, forKey: .text)
        case .image(let hash, let width):
            try container.encode("image", forKey: .type)
            try container.encode(hash, forKey: .hash)
            try container.encode(width, forKey: .width)
        }
    }
}

public extension Note {
    func encoded() throws -> Data {
        let wire = WireNote(
            version: Note.currentVersion,
            blocks: blocks.map { block in
                switch block {
                case .text(let value): return .text(value)
                case .image(let hash, let width): return .image(hash: hash, width: width)
                }
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(wire)
    }

    static func decoded(from data: Data) throws -> Note {
        let probe: VersionProbe
        do {
            probe = try JSONDecoder().decode(VersionProbe.self, from: data)
        } catch {
            throw NoteDecodeError.malformed(String(describing: error))
        }
        if probe.version > Note.currentVersion {
            throw NoteDecodeError.newerVersion(probe.version)
        }
        let wire: WireNote
        do {
            wire = try JSONDecoder().decode(WireNote.self, from: data)
        } catch {
            throw NoteDecodeError.malformed(String(describing: error))
        }
        return Note(blocks: wire.blocks.map { block in
            switch block {
            case .text(let value): return .text(value)
            case .image(let hash, let width): return .image(hash: hash, width: width)
            }
        })
    }
}

public extension Note {
    /// Decodes blocks while ignoring the version field, used only to display a
    /// note written by a newer Blot. The result is never written back.
    static func decodedIgnoringVersion(from data: Data) throws -> Note {
        try decoded(from: data.replacingVersionField())
    }
}

private extension Data {
    func replacingVersionField() -> Data {
        guard var object = try? JSONSerialization.jsonObject(with: self) as? [String: Any] else {
            return self
        }
        object["version"] = Note.currentVersion
        return (try? JSONSerialization.data(withJSONObject: object)) ?? self
    }
}
