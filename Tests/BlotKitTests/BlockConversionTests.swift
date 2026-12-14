import AppKit
import Testing
import NoteCore
@testable import BlotKit

final class BlockConversionTests {
    private let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular),
    ]

    @Test func TextOnlyRoundTrip() {
        let note = Note(blocks: [.text("hello\n\tworld")])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(BlockConversion.note(from: string) == note)
    }

    @Test func ImageBecomesOneAttachmentCharacter() {
        let note = Note(blocks: [.text("a"), .image(hash: "h1", width: nil), .text("b")])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(string.length == 3)
        #expect((string.string as NSString).character(at: 1) == attachmentCharacter)
    }

    @Test func ImageRoundTripPreservesHashAndWidth() {
        let note = Note(blocks: [.text("x"), .image(hash: "abc", width: 640)])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(BlockConversion.note(from: string) == note)
    }

    @Test func ConsecutiveImagesRoundTrip() {
        let note = Note(blocks: [
            .image(hash: "a", width: nil),
            .image(hash: "b", width: 100),
        ])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(BlockConversion.note(from: string) == note)
    }

    @Test func EmptyNoteRoundTripsAsNoBlocks() {
        #expect(BlockConversion.note(from: NSAttributedString(string: "")) == Note(blocks: []))
    }

    @Test func PlainAttachmentCharacterWithoutAttachmentIsTreatedAsText() {
        let plain = NSAttributedString(string: "a\u{FFFC}b", attributes: attrs)
        #expect(BlockConversion.note(from: plain) == Note(blocks: [.text("a\u{FFFC}b")]))
    }

    // MARK: - Self-review probes for the round trip

    @Test func LeadingImageRoundTrips() {
        let note = Note(blocks: [.image(hash: "first", width: nil), .text("tail")])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(BlockConversion.note(from: string) == note)
    }

    @Test func ImageOnlyNoteRoundTrips() {
        let note = Note(blocks: [.image(hash: "solo", width: 120)])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(BlockConversion.note(from: string) == note)
    }

    @Test func EmptyTextBlockBetweenImagesDoesNotMergeTheImages() {
        let note = Note(blocks: [
            .image(hash: "a", width: nil),
            .text(""),
            .image(hash: "b", width: nil),
        ])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(string.length == 2)
        // An empty text run leaves no trace in the storage, so it cannot come back;
        // the two images must still come back as two separate blocks.
        #expect(BlockConversion.note(from: string) == Note(blocks: [
            .image(hash: "a", width: nil),
            .image(hash: "b", width: nil),
        ]))
    }

    @Test func TextContainingAttachmentCharacterRoundTrips() {
        let note = Note(blocks: [.text("a\u{FFFC}b"), .image(hash: "h", width: nil)])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(BlockConversion.note(from: string) == note)
    }

    @Test func ForeignAttachmentIsTreatedAsText() {
        let storage = NSMutableAttributedString(string: "x\u{FFFC}y", attributes: attrs)
        storage.addAttribute(
            .attachment,
            value: NSTextAttachment(data: nil, ofType: nil),
            range: NSRange(location: 1, length: 1)
        )
        // Only a BlotAttachment is an image block; any other attachment cannot be
        // represented in the note model, so its character survives as text.
        #expect(BlockConversion.note(from: storage) == Note(blocks: [.text("x\u{FFFC}y")]))
    }

    @Test func TextRunsCarryTheSuppliedAttributes() {
        let note = Note(blocks: [.text("ab"), .image(hash: "h", width: nil)])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        let font = string.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        #expect(font == attrs[.font] as? NSFont)
    }

    @Test func AttachmentCarriesHashAndWidth() {
        let note = Note(blocks: [.image(hash: "asset", width: 512)])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        let attachment = string.attribute(.attachment, at: 0, effectiveRange: nil) as? BlotAttachment
        #expect(attachment?.assetHash == "asset")
        #expect(attachment?.width == 512)
        #expect(attachment?.sizeSource == nil)
    }

    @Test func SharedAttachmentInstanceStillGivesOneBlockPerCharacter() {
        let attachment = BlotAttachment(hash: "shared", width: nil)
        let storage = NSMutableAttributedString(
            string: "\u{FFFC}\u{FFFC}",
            attributes: attrs
        )
        // AppKit collapses the two characters into a single attribute run because
        // they carry the same value; both images must survive anyway.
        storage.addAttribute(
            .attachment,
            value: attachment,
            range: NSRange(location: 0, length: 2)
        )
        #expect(BlockConversion.note(from: storage) == Note(blocks: [
            .image(hash: "shared", width: nil),
            .image(hash: "shared", width: nil),
        ]))
    }
}
