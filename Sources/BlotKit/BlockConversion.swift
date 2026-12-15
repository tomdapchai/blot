import AppKit
import NoteCore

/// The single character that stands in for an image block in text storage.
public let attachmentCharacter: unichar = 0xFFFC

/// An image block as it exists in text storage. It carries no image data of its
/// own: the asset lives in the note package, addressed by `assetHash`, and the
/// cell asks `sizeSource` how wide the text container is when `width` is nil.
public final class BlotAttachment: NSTextAttachment {
    /// The asset hash from the note's image block. It cannot be called `hash`:
    /// `NSObject` already declares `hash: Int`, and Swift rejects a subclass
    /// property of a different type under the same name, even `@nonobjc` or in
    /// an extension.
    public let assetHash: String
    public var width: Double?
    /// True while the image should follow the text column width. Cleared when
    /// the user resizes it by hand, so a manual size survives window resizes.
    public var fitsWidth: Bool = false
    /// Width computed at runtime for a fit-to-width image, in points. Never
    /// persisted: the note keeps `width == nil` meaning "fit the column", and
    /// this is what layout and drawing both read so they cannot disagree.
    public var resolvedWidth: CGFloat?
    /// Supplies the text container width so the cell can fit images to it.
    public weak var sizeSource: ImageSizing?
    /// Supplies thumbnails for drawing and the full bitmap for the overlay.
    public weak var imageProvider: ImageProviding?

    public init(hash: String, width: Double?) {
        self.assetHash = hash
        self.width = width
        super.init(data: nil, ofType: nil)
        self.fileWrapper = nil
    }

    required init?(coder: NSCoder) { nil }
}

@MainActor
public protocol ImageSizing: AnyObject {
    var availableWidth: CGFloat { get }
}

public enum BlockConversion {
    /// Text blocks become attributed runs; each image block becomes exactly one
    /// attachment character.
    public static func attributedString(
        from note: Note,
        attributes: [NSAttributedString.Key: Any]
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for block in note.blocks {
            switch block {
            case .text(let value):
                result.append(NSAttributedString(string: value, attributes: attributes))
            case .image(let hash, let width):
                let attachment = BlotAttachment(hash: hash, width: width)
                attachment.fitsWidth = (width == nil)
                let character = NSMutableAttributedString(attachment: attachment)
                result.append(character)
            }
        }
        return result
    }

    /// Walks the storage in order and rebuilds the block list. Text runs are
    /// coalesced, so the only structural information carried by the storage is
    /// an image's place in the text: consecutive images stay separate blocks.
    public static func note(from storage: NSAttributedString) -> Note {
        var blocks: [Block] = []
        var pending = ""

        let string = storage.string as NSString
        storage.enumerateAttribute(
            .attachment,
            in: NSRange(location: 0, length: storage.length)
        ) { value, range, _ in
            guard let attachment = value as? BlotAttachment else {
                // A bare U+FFFC has no attachment behind it, so it is just text.
                pending += string.substring(with: range)
                return
            }
            // One block per attachment character, never one per run: AppKit merges
            // equal attribute values into a single run, and two placeholders can
            // carry the very same attachment object (a paste, say). Losing one of
            // them would shift every image after it.
            for offset in range.location ..< NSMaxRange(range) {
                if string.character(at: offset) == attachmentCharacter {
                    if !pending.isEmpty {
                        blocks.append(.text(pending))
                        pending = ""
                    }
                    blocks.append(.image(hash: attachment.assetHash, width: attachment.width))
                } else {
                    pending += string.substring(with: NSRange(location: offset, length: 1))
                }
            }
        }

        if !pending.isEmpty {
            blocks.append(.text(pending))
        }
        return Note(blocks: blocks)
    }
}
