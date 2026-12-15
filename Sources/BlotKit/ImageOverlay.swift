import AppKit

/// Full-resolution image viewer, layered over the window's content view.
///
/// Deliberately an in-window view rather than a sheet: sheets animate, and this
/// app does not. The overlay owns the only full-resolution bitmap in memory for
/// as long as it is visible; `dismiss()` drops it.
public final class ImageOverlayView: NSView {
    private let image: NSImage

    public init(image: NSImage) {
        self.image = image
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.92).cgColor
    }

    public required init?(coder: NSCoder) { return nil }

    public override var acceptsFirstResponder: Bool { true }

    public static func present(image: NSImage, in window: NSWindow) {
        guard let content = window.contentView else { return }
        let overlay = ImageOverlayView(image: image)
        overlay.frame = content.bounds
        overlay.autoresizingMask = [.width, .height]
        content.addSubview(overlay)
        window.makeFirstResponder(overlay)
    }

    public func dismiss() {
        removeFromSuperview()
    }

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let inset: CGFloat = 24
        let available = bounds.insetBy(dx: inset, dy: inset)
        guard available.width > 1, available.height > 1,
              image.size.width > 0, image.size.height > 0 else { return }
        let scale = min(available.width / image.size.width, available.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let rect = NSRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        image.draw(in: rect)
    }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { dismiss(); return }
        super.keyDown(with: event)
    }

    public override func mouseDown(with event: NSEvent) {
        dismiss()
    }
}
