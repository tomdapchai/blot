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
    private(set) var tabOffset: CGFloat = 0
    private let minTabWidth: CGFloat = 64
    private let maxTabWidth: CGFloat = 220
    private let newTabWidth: CGFloat = 28

    public override var isFlipped: Bool { true }

    public func update(titles: [String], selectedIndex: Int) {
        guard self.titles != titles || self.selectedIndex != selectedIndex else { return }
        self.titles = titles
        self.selectedIndex = selectedIndex
        revealSelectedTab()
        needsDisplay = true
        needsLayout = true
    }

    private var tabAreaWidth: CGFloat { max(0, bounds.width - newTabWidth) }

    var tabWidth: CGFloat {
        guard !titles.isEmpty else { return 0 }
        let available = tabAreaWidth
        // Tabs shrink past 100 pt so that a dozen of them, plus the `+`, still fit
        // inside the strip instead of running off its right edge.
        return max(minTabWidth, min(maxTabWidth, available / CGFloat(titles.count)))
    }

    func tabRect(_ index: Int) -> NSRect {
        NSRect(
            x: CGFloat(index) * tabWidth - tabOffset,
            y: 0,
            width: tabWidth,
            height: bounds.height
        )
    }

    /// A tab is drawn and clickable only where it intersects the strip's tab
    /// area (the `+` keeps its own space at the right edge).
    private func isOnStrip(_ index: Int) -> Bool {
        let rect = tabRect(index)
        return rect.maxX > 0 && rect.minX < tabAreaWidth
    }

    /// Keeps the selected tab inside the visible part of the strip. When there
    /// are more tabs than fit at the minimum width, the row slides instead of
    /// hiding the newly created/selected tab past the right edge.
    private func revealSelectedTab() {
        let total = CGFloat(titles.count) * tabWidth
        let maxOffset = max(0, total - tabAreaWidth)
        tabOffset = min(max(0, tabOffset), maxOffset)
        guard titles.indices.contains(selectedIndex) else {
            tabOffset = 0
            return
        }
        let minX = CGFloat(selectedIndex) * tabWidth
        let maxX = minX + tabWidth
        if minX < tabOffset {
            tabOffset = minX
        } else if maxX > tabOffset + tabAreaWidth {
            tabOffset = maxX - tabAreaWidth
        }
        tabOffset = min(max(0, tabOffset), maxOffset)
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        revealSelectedTab()
        needsDisplay = true
    }

    /// True when a click at `point` (window coordinates) lands on a tab, its
    /// close button, or the new-tab button rather than the empty header.
    func isTabControlPoint(inWindow point: NSPoint) -> Bool {
        let local = convert(point, from: nil)
        if newTabRect.contains(local) { return true }
        guard local.x < tabAreaWidth else { return false }
        return titles.indices.contains { isOnStrip($0) && tabRect($0).contains(local) }
    }

    public override func scrollWheel(with event: NSEvent) {
        let total = CGFloat(titles.count) * tabWidth
        let maxOffset = max(0, total - tabAreaWidth)
        guard maxOffset > 0 else {
            super.scrollWheel(with: event)
            return
        }
        let raw = event.scrollingDeltaX != 0
            ? event.scrollingDeltaX
            : -event.scrollingDeltaY
        let delta = event.hasPreciseScrollingDeltas ? raw : raw * 12
        tabOffset = min(max(0, tabOffset - delta), maxOffset)
        needsDisplay = true
    }

    private var newTabRect: NSRect {
        // Pinned inside the strip: with many tabs the row of tabs would otherwise
        // push the `+` out of reach, which is the only way to open more.
        let contentEnd = CGFloat(titles.count) * tabWidth - tabOffset
        let x = min(max(0, contentEnd), max(0, bounds.width - newTabWidth))
        return NSRect(x: x, y: 0, width: newTabWidth, height: bounds.height)
    }

    private func closeRect(_ index: Int) -> NSRect {
        let rect = tabRect(index)
        return NSRect(x: rect.maxX - 18, y: rect.midY - 6, width: 12, height: 12)
    }

    // The strip chooses its colours rather than asking the system for them: inside
    // the vibrant titlebar the system "background" colours resolve to a mid grey
    // (176) in light, not the near-white grey of the reference app, and no single
    // system colour is both that and darker than the page in dark.
    private struct Palette {
        let bar: NSColor
        let activeTab: NSColor
        let inactiveTab: NSColor
        let separator: NSColor
        let activeTitle: NSColor
        let inactiveTitle: NSColor
    }

    private static func palette(for appearance: NSAppearance) -> Palette {
        switch appearance.bestMatch(from: [.aqua, .darkAqua]) {
        case .darkAqua:
            return Palette(
                bar: NSColor(white: 0.13, alpha: 1),
                activeTab: NSColor(white: 0.25, alpha: 1),
                inactiveTab: NSColor(white: 0.16, alpha: 1),
                separator: NSColor(white: 0.28, alpha: 1),
                activeTitle: NSColor(white: 0.95, alpha: 1),
                inactiveTitle: NSColor(white: 0.62, alpha: 1)
            )
        default:
            return Palette(
                bar: NSColor(white: 0.92, alpha: 1),
                activeTab: NSColor(white: 1.0, alpha: 1),
                inactiveTab: NSColor(white: 0.88, alpha: 1),
                separator: NSColor(white: 0.80, alpha: 1),
                activeTitle: NSColor(white: 0.13, alpha: 1),
                inactiveTitle: NSColor(white: 0.42, alpha: 1)
            )
        }
    }

    /// The bar's own colour, so the window can paint the titlebar behind the
    /// traffic lights with it. One palette, one source of truth.
    public static func barColor(for appearance: NSAppearance) -> NSColor {
        palette(for: appearance).bar
    }

    /// Every pixel of the strip is painted by `draw`, so no titlebar material may
    /// show through behind it.
    public override var isOpaque: Bool { true }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    public override func draw(_ dirtyRect: NSRect) {
        // Resolved per draw: the palette follows the view's effective appearance,
        // so switching Light/Dark repaints the strip in the right colours.
        let palette = Self.palette(for: effectiveAppearance)

        // Flat fills only: a bar, a tab the colour of the page it opens onto, and
        // inactive tabs a shade off the bar. No material, no blur.
        palette.bar.setFill()
        bounds.fill()

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: tabAreaWidth, height: bounds.height)).addClip()
        for (index, title) in titles.enumerated() where isOnStrip(index) {
            let rect = tabRect(index)
            let isSelected = index == selectedIndex
            (isSelected ? palette.activeTab : palette.inactiveTab).setFill()
            rect.fill()

            // Between tabs only: the strip's left edge meets the first tab and its
            // right edge is the bar, so neither gets a rule.
            if index > 0 {
                palette.separator.setFill()
                NSRect(x: rect.minX, y: 6, width: 1, height: rect.height - 12).fill()
            }

            let textRect = NSRect(x: rect.minX + 8, y: rect.midY - 8, width: rect.width - 34, height: 16)
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingMiddle
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12),
                .foregroundColor: isSelected ? palette.activeTitle : palette.inactiveTitle,
                .paragraphStyle: style,
            ]
            (title as NSString).draw(in: textRect, withAttributes: attributes)

            if isSelected || hoveredIndex == index {
                (isSelected ? palette.activeTitle : palette.inactiveTitle).withAlphaComponent(0.85).setStroke()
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
        NSGraphicsContext.restoreGraphicsState()

        let plus = newTabRect
        palette.inactiveTitle.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1.2
        path.move(to: NSPoint(x: plus.midX - 5, y: plus.midY))
        path.line(to: NSPoint(x: plus.midX + 5, y: plus.midY))
        path.move(to: NSPoint(x: plus.midX, y: plus.midY - 5))
        path.line(to: NSPoint(x: plus.midX, y: plus.midY + 5))
        path.stroke()

        // Hairline between the tab panel and the editor page. It runs across
        // the whole strip, including under the active tab, so the two sections
        // are visibly separate in both themes.
        palette.separator.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let onControl = newTabRect.contains(point) || (
            point.x < tabAreaWidth && titles.indices.contains {
                isOnStrip($0) && tabRect($0).contains(point)
            }
        )
        if event.clickCount == 2, onControl {
            // Opening the rename dialog (or clicking + twice) is not a
            // titlebar double-click: keep AppKit from also zooming the window.
            (window as? MainWindowController.BlotWindow)?.suppressZoomForCurrentEvent()
        }
        if newTabRect.contains(point) {
            delegate?.tabStripDidRequestNewTab(self)
            return
        }
        guard point.x < tabAreaWidth else { return }
        for index in titles.indices where isOnStrip(index) && tabRect(index).contains(point) {
            if closeRect(index).insetBy(dx: -4, dy: -4).contains(point) {
                // The first click of a double-click closes the tab; the second
                // arrives over whatever tab slid into its place, so it must not
                // close again.
                if event.clickCount == 1 {
                    delegate?.tabStrip(self, didClose: index)
                }
            } else if event.clickCount == 2 {
                // Let the double-click event finish before running the modal
                // rename alert; doing it inside mouseDown lets AppKit also
                // treat the titlebar click as a window zoom.
                let target = index
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.titles.indices.contains(target) else { return }
                    self.delegate?.tabStrip(self, didRequestRename: target)
                }
            } else {
                delegate?.tabStrip(self, didSelect: index)
            }
            return
        }
        // The rest of the strip is the window's header: dragging it moves the
        // window, rather than only the small titlebar area beside the traffic
        // lights being draggable.
        window?.performDrag(with: event)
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
        let newHover = point.x < tabAreaWidth
            ? titles.indices.first { isOnStrip($0) && tabRect($0).contains(point) }
            : nil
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
