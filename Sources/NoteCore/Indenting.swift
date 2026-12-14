import Foundation

/// One in-place edit made by `Indenting`, described against the *original* text
/// so a caller holding an attributed string can apply it without replacing the
/// whole storage (which would destroy attachments and their attributes).
public struct IndentChange: Equatable {
    /// Location in the *original* text, in UTF-16 units.
    public var location: Int
    /// Characters removed at that location (0 for a pure insertion).
    public var removedLength: Int
    /// Text inserted at that location.
    public var inserted: String

    public init(location: Int, removedLength: Int, inserted: String) {
        self.location = location
        self.removedLength = removedLength
        self.inserted = inserted
    }
}

public struct TextEdit: Equatable {
    public var text: String
    public var selection: NSRange
    /// The same edit as `text`, expressed as ascending edits against the original
    /// text. Empty when the caller should fall back to replacing everything.
    public var changes: [IndentChange]

    public init(text: String, selection: NSRange, changes: [IndentChange] = []) {
        self.text = text
        self.selection = selection
        self.changes = changes
    }
}

public enum Indenting {
    public static let tabWidth = 4

    public static func indent(_ text: String, selection: NSRange) -> TextEdit {
        let lines = LineRange.lineStarts(in: text, selection: selection)
        guard !lines.isEmpty else {
            return TextEdit(text: text, selection: selection)
        }

        let mutable = NSMutableString(string: text)
        var inserted = 0
        var changes: [IndentChange] = []
        for line in lines {
            changes.append(IndentChange(location: line, removedLength: 0, inserted: "\t"))
            let location = line + inserted
            mutable.insert("\t", at: location)
            inserted += 1
        }

        let newText = mutable as String
        let selectionStart = selection.location + countLines(startingAtOrBefore: lines, location: selection.location)
        let selectionEnd = selection.location + selection.length + inserted
        return TextEdit(
            text: newText,
            selection: NSRange(location: selectionStart, length: max(0, selectionEnd - selectionStart)),
            changes: changes
        )
    }

    public static func outdent(_ text: String, selection: NSRange) -> TextEdit {
        let lines = LineRange.lineStarts(in: text, selection: selection)
        guard !lines.isEmpty else {
            return TextEdit(text: text, selection: selection)
        }

        let selectionEnd = selection.location + selection.length
        let mutable = NSMutableString(string: text)
        var removedTotal = 0
        var removedBeforeSelectionStart = 0
        var removedBeforeSelectionEnd = 0
        var changes: [IndentChange] = []

        for line in lines {
            let adjusted = line - removedTotal
            guard adjusted < mutable.length else { continue }

            // One tab, or up to `tabWidth` spaces. Anything else (including a
            // newline on an empty line) leaves the line alone.
            var width = 0
            if mutable.character(at: adjusted) == 0x09 {
                width = 1
            } else {
                while width < tabWidth,
                      adjusted + width < mutable.length,
                      mutable.character(at: adjusted + width) == 0x20 {
                    width += 1
                }
            }
            guard width > 0 else { continue }

            mutable.deleteCharacters(in: NSRange(location: adjusted, length: width))
            changes.append(IndentChange(location: line, removedLength: width, inserted: ""))
            removedTotal += width
            // A removal starts at the line's original start offset, so it pulls
            // each endpoint back only by the part of it that lies before it.
            removedBeforeSelectionStart += max(0, min(width, selection.location - line))
            removedBeforeSelectionEnd += max(0, min(width, selectionEnd - line))
        }

        let newText = mutable as String
        let newStart = max(0, selection.location - removedBeforeSelectionStart)
        let newEnd = max(newStart, selectionEnd - removedBeforeSelectionEnd)
        return TextEdit(text: newText, selection: NSRange(location: newStart, length: newEnd - newStart), changes: changes)
    }

    private static func countLines(startingAtOrBefore lines: [Int], location: Int) -> Int {
        lines.filter { $0 <= location }.count
    }
}

enum LineRange {
    /// Absolute character offsets of every line start touched by the selection.
    /// A selection ending exactly at a line start does not include that line.
    static func lineStarts(in text: String, selection: NSRange) -> [Int] {
        let ns = text as NSString
        let length = ns.length

        if length == 0 {
            return [0]
        }

        let start = min(max(0, selection.location), length)
        let end = min(max(0, selection.location + selection.length), length)
        let effectiveEnd = (selection.length > 0 && end > start) ? end - 1 : start

        var starts: [Int] = []
        var index = 0
        while index <= effectiveEnd {
            if index == 0 || ns.character(at: index - 1) == 0x0A {
                starts.append(index)
            }
            index += 1
        }
        if starts.isEmpty { starts = [start] }
        return starts
    }
}
