import AppKit

/// The suggestion list drawn inside the completion panel.
///
/// A plain view rather than an NSTableView: a non-activating child panel
/// renders the table's selection as an inactive grey capsule that barely
/// contrasts with a light editor, and the table's column padding leaves a
/// fixed-width slab of empty space after short suggestions. Drawing the rows
/// directly keeps the list compact, square, and visibly framed, close to the
/// list NotepadNext shows.
final class CompletionListView: NSView {
    var items: [String] = [] {
        didSet { needsDisplay = true }
    }

    var selectedIndex: Int = 0 {
        didSet {
            if selectedIndex != oldValue { needsDisplay = true }
        }
    }

    var font: NSFont = Theme.editorFont(size: Theme.editorFontSize, monospaced: true) {
        didSet { needsDisplay = true }
    }

    /// Called with the row index when a row is clicked.
    var onChoose: ((Int) -> Void)?

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    static func rowHeight(for font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading) + 3
    }

    static func size(for items: [String], font: NSFont) -> NSSize {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let widest = items
            .map { ($0 as NSString).size(withAttributes: attributes).width }
            .max() ?? 0
        let width = min(340, max(64, ceil(widest) + 16))
        let height = CGFloat(items.count) * rowHeight(for: font) + 2
        return NSSize(width: width, height: height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let background = isDark
            ? NSColor(white: 0.14, alpha: 1)
            : NSColor.white
        let border = isDark
            ? NSColor(white: 0.42, alpha: 1)
            : NSColor(white: 0.60, alpha: 1)
        let textColor = isDark
            ? NSColor(white: 0.93, alpha: 1)
            : NSColor(white: 0.10, alpha: 1)

        background.setFill()
        bounds.fill()

        let rowH = Self.rowHeight(for: font)
        let lineH = ceil(font.ascender - font.descender + font.leading)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail

        for (index, item) in items.enumerated() {
            let row = NSRect(
                x: 1,
                y: 1 + CGFloat(index) * rowH,
                width: bounds.width - 2,
                height: rowH
            )
            let isSelected = index == selectedIndex
            if isSelected {
                NSColor.controlAccentColor.setFill()
                row.fill()
            }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: isSelected ? NSColor.white : textColor,
                .paragraphStyle: style,
            ]
            let textRect = NSRect(
                x: row.minX + 7,
                y: row.minY + floor((rowH - lineH) / 2),
                width: row.width - 14,
                height: lineH
            )
            (item as NSString).draw(in: textRect, withAttributes: attributes)
        }

        border.setStroke()
        let frame = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
        frame.lineWidth = 1
        frame.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let rowH = Self.rowHeight(for: font)
        let row = Int((point.y - 1) / rowH)
        guard row >= 0, row < items.count else { return }
        selectedIndex = row
        onChoose?(row)
    }
}
