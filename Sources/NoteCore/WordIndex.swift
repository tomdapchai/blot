import Foundation

public struct WordIndex: Sendable {
    private struct Entry {
        var count: Int
        var casing: [String: Int]
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    public var wordCount: Int { entries.count }

    public mutating func rebuild(from text: String) {
        var fresh: [String: Entry] = [:]
        for word in WordIndex.words(in: text) {
            let key = word.lowercased()
            var entry = fresh[key] ?? Entry(count: 0, casing: [:])
            entry.count += 1
            entry.casing[word, default: 0] += 1
            fresh[key] = entry
        }
        entries = fresh
    }

    public func suggestions(for prefix: String, limit: Int) -> [String] {
        let needle = prefix.lowercased()
        guard !needle.isEmpty, limit > 0 else { return [] }

        var matches: [(key: String, count: Int, casing: String)] = []
        for (key, entry) in entries where key.hasPrefix(needle) && key != needle {
            let best = entry.casing.max { left, right in
                if left.value != right.value { return left.value < right.value }
                return left.key > right.key
            }
            matches.append((key, entry.count, best?.key ?? key))
        }

        matches.sort { left, right in
            if left.count != right.count { return left.count > right.count }
            return left.key < right.key
        }

        return matches.prefix(limit).map(\.casing)
    }

    static func words(in text: String) -> [String] {
        var result: [String] = []
        var current = String.UnicodeScalarView()

        func flush() {
            guard current.count >= 2 else {
                current.removeAll()
                return
            }
            result.append(String(current))
            current.removeAll()
        }

        for scalar in text.unicodeScalars {
            let isWord = CharacterSet.alphanumerics.contains(scalar)
                || scalar == "_"
                || CharacterSet.nonBaseCharacters.contains(scalar)
            if isWord {
                current.append(scalar)
            } else {
                flush()
            }
        }
        flush()
        return result
    }
}
