import AppKit

public protocol TabStripViewDelegate: AnyObject {
    func tabStripDidRequestNewTab(_ strip: TabStripView)
    func tabStrip(_ strip: TabStripView, didSelect index: Int)
    func tabStrip(_ strip: TabStripView, didClose index: Int)
    func tabStrip(_ strip: TabStripView, didRequestRename index: Int)
}

public final class TabStripView: NSView {
    public weak var delegate: TabStripViewDelegate?

    private var titles: [String] = []
    private var selectedIndex = 0
    private var hoveredIndex: Int?
    private let minTabWidth: CGFloat = 100
    private let maxTabWidth: CGFloat = 220
    private let newTabWidth: CGFloat = 28

    public override var isFlipped: Bool { true }

    public func update(titles: [String], selectedIndex: Int) {
        self.titles = titles
        self.selectedIndex = selectedIndex
        needsDisplay = true
        needsLayout = true
    }

    private var tabWidth: CGFloat {
        guard !titles.isEmpty else { return 0 }
        let available = bounds.width - newTabWidth
        return min(maxTabWidth, max(minTabWidth, available / CGFloat(titles.count)))
    }

    private func tabRect(_ index: Int) -> NSRect {
        NSRect(x: CGFloat(index) * tabWidth, y: 0, width: tabWidth, height: bounds.height)
    }

    private var newTabRect: NSRect {
        NSRect(x: CGFloat(titles.count) * tabWidth, y: 0, width: newTabWidth, height: bounds.height)
    }

    private func closeRect(_ index: Int) -> NSRect {
        let rect = tabRect(index)
        return NSRect(x: rect.maxX - 18, y: rect.midY - 6, width: 12, height: 12)
    }

    // The strip is a bar, the active tab is the page it opens onto, and the
    // inactive tabs are the bar again, so only the selected tab merges into the
    // editor underneath.
    private func stripFill() -> NSColor {
        NSColor.underPageBackgroundColor
    }

    private func activeTabFill() -> NSColor {
        NSColor.textBackgroundColor
    }

    private func inactiveTabFill() -> NSColor {
        NSColor.underPageBackgroundColor
    }

    public override func draw(_ dirtyRect: NSRect) {
        // The strip paints its own background across its full bounds so the tab
        // bar reads as a bar rather than a floating block: a plain fill, no
        // material, no blur.
        stripFill().setFill()
        bounds.fill()

        for (index, title) in titles.enumerated() {
            let rect = tabRect(index)
            let isSelected = index == selectedIndex
            // The active tab is the page colour, so it joins the editor below;
            // the bar behind it is the greyer `underPageBackgroundColor`. An
            // inactive tab keeps the bar's colour and is separated by a hairline.
            (isSelected ? activeTabFill() : inactiveTabFill()).setFill()
            rect.fill()

            if index > 0 {
                NSColor.separatorColor.setFill()
                NSRect(x: rect.minX, y: 6, width: 1, height: rect.height - 12).fill()
            }

            let textRect = NSRect(x: rect.minX + 8, y: rect.midY - 8, width: rect.width - 34, height: 16)
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingMiddle
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12),
                .foregroundColor: isSelected
                    ? NSColor.labelColor
                    : NSColor.secondaryLabelColor,
                .paragraphStyle: style,
            ]
            (title as NSString).draw(in: textRect, withAttributes: attributes)

            if isSelected || hoveredIndex == index {
                NSColor.secondaryLabelColor.setStroke()
                let close = closeRect(index)
                let path = NSBezierPath()
                path.lineWidth = 1.2
                path.move(to: NSPoint(x: close.minX + 2, y: close.minY + 2))
                path.line(to: NSPoint(x: close.maxX - 2, y: close.maxY - 2))
                path.move(to: NSPoint(x: close.maxX - 2, y: close.minY + 2))
                path.line(to: NSPoint(x: close.minX + 2, y: close.maxY - 2))
                path.stroke()
            }
        }

        let plus = newTabRect
        NSColor.secondaryLabelColor.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1.2
        path.move(to: NSPoint(x: plus.midX - 5, y: plus.midY))
        path.line(to: NSPoint(x: plus.midX + 5, y: plus.midY))
        path.move(to: NSPoint(x: plus.midX, y: plus.midY - 5))
        path.line(to: NSPoint(x: plus.midX, y: plus.midY + 5))
        path.stroke()
    }

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if newTabRect.contains(point) {
            delegate?.tabStripDidRequestNewTab(self)
            return
        }
        for index in titles.indices where tabRect(index).contains(point) {
            if closeRect(index).insetBy(dx: -4, dy: -4).contains(point) {
                delegate?.tabStrip(self, didClose: index)
            } else if event.clickCount == 2 {
                delegate?.tabStrip(self, didRequestRename: index)
            } else {
                delegate?.tabStrip(self, didSelect: index)
            }
            return
        }
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    public override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let newHover = titles.indices.first { tabRect($0).contains(point) }
        if newHover != hoveredIndex {
            hoveredIndex = newHover
            needsDisplay = true
        }
    }

    public override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
        needsDisplay = true
    }
}
