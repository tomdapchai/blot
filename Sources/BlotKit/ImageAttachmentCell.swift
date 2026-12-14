import AppKit

/// Supplies image bitmaps for attachments. Thumbnails are display-sized and
/// cached; the full-resolution bitmap is only ever requested by the overlay.
public protocol ImageProviding: AnyObject {
    func thumbnail(for hash: String) -> NSImage?
    func fullImage(for hash: String) -> NSImage?
}

/// Sizes and draws one image block. The cell asks for a thumbnail, never the
/// full-resolution asset, so the drawing path stays inside the thumbnail cap.
public final class ImageAttachmentCell: NSTextAttachmentCell {
    private weak var blotAttachment: BlotAttachment?

    public init(attachment: BlotAttachment) {
        self.blotAttachment = attachment
        super.init(imageCell: nil)
    }

    public required init(coder: NSCoder) {
        fatalError("ImageAttachmentCell is created programmatically, never decoded")
    }

    private var placeholderSize: NSSize { NSSize(width: 160, height: 90) }

    private func displaySize() -> NSSize {
        guard let attachment = blotAttachment else { return placeholderSize }
        guard let image = attachment.imageProvider?.thumbnail(for: attachment.assetHash),
              image.size.width > 0, image.size.height > 0 else {
            return placeholderSize
        }
        let available = max(40, attachment.sizeSource?.availableWidth ?? image.size.width)
        let requested = attachment.width.map { CGFloat($0) } ?? image.size.width
        let width = min(max(40, requested), available)
        return NSSize(width: width, height: width * image.size.height / image.size.width)
    }

    public override func cellSize() -> NSSize {
        displaySize()
    }

    public override func cellFrame(
        for textContainer: NSTextContainer,
        proposedLineFragment lineFrag: NSRect,
        glyphPosition position: NSPoint,
        characterIndex charIndex: Int
    ) -> NSRect {
        let size = displaySize()
        return NSRect(x: 0, y: 0, width: size.width, height: size.height)
    }

    public override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        guard let attachment = blotAttachment,
              let image = attachment.imageProvider?.thumbnail(for: attachment.assetHash) else {
            NSColor.quaternaryLabelColor.setFill()
            cellFrame.fill()
            return
        }
        image.draw(
            in: cellFrame,
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
    }
}
