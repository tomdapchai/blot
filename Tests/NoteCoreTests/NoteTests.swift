import Foundation
import Testing
@testable import NoteCore

final class NoteTests {
    @Test func testRoundTripPreservesTextExactly() throws {
        let text = "xin chào 👋\n\ttabbed line\n  spaces\n"
        let note = Note(blocks: [.text(text)])
        let decoded = try Note.decoded(from: note.encoded())
        #expect(decoded == note)
    }

    @Test func testRoundTripPreservesCJKText() throws {
        let text = "日本語のメモ\n中文备注\n"
        let note = Note(blocks: [.text(text)])
        let decoded = try Note.decoded(from: note.encoded())
        #expect(decoded == note)
    }

    @Test func testRoundTripWithLeadingImage() throws {
        let note = Note(blocks: [
            .image(hash: "lead", width: nil),
            .text("x"),
        ])
        let decoded = try Note.decoded(from: note.encoded())
        #expect(decoded == note)
    }

    @Test func testRoundTripWithTrailingImage() throws {
        let note = Note(blocks: [
            .text("x"),
            .image(hash: "trail", width: 320),
        ])
        let decoded = try Note.decoded(from: note.encoded())
        #expect(decoded == note)
    }

    @Test func testRoundTripWithImagesBetweenText() throws {
        let note = Note(blocks: [
            .text("before\n"),
            .image(hash: "abc123", width: nil),
            .image(hash: "def456", width: 640),
            .text("after\n"),
        ])
        let decoded = try Note.decoded(from: note.encoded())
        #expect(decoded == note)
    }

    @Test func testEncodedShapeIsReadableJSON() throws {
        let note = Note(blocks: [.text("hi"), .image(hash: "h", width: 200)])
        let json = try JSONSerialization.jsonObject(with: note.encoded()) as? [String: Any]
        #expect(json?["version"] as? Int == 1)
        let blocks = json?["blocks"] as? [[String: Any]]
        #expect(blocks?.count == 2)
        #expect(blocks?[0]["type"] as? String == "text")
        #expect(blocks?[0]["text"] as? String == "hi")
        #expect(blocks?[1]["type"] as? String == "image")
        #expect(blocks?[1]["hash"] as? String == "h")
        #expect(blocks?[1]["width"] as? Double == 200)
    }

    @Test func testNilWidthOmitsKeyOrWritesNull() throws {
        let note = Note(blocks: [.image(hash: "h", width: nil)])
        let decoded = try Note.decoded(from: note.encoded())
        #expect(decoded == note)
    }

    @Test func TextLengthCountsOnlyText() {
        let note = Note(blocks: [.text("12345"), .image(hash: "a", width: nil), .text("67")])
        #expect(note.textLength == 7)
    }

    @Test func ImageHashesListsEveryImageInOrder() {
        let note = Note(blocks: [.text("x"), .image(hash: "a", width: nil), .image(hash: "b", width: nil)])
        #expect(note.imageHashes == ["a", "b"])
    }

    @Test func NewerVersionIsRejected() {
        let data = #"{"version":2,"blocks":[{"type":"text","text":"future"}]}"#.data(using: .utf8)!
        #expect(throws: NoteDecodeError.newerVersion(2)) {
            try Note.decoded(from: data)
        }
    }

    @Test func NewerVersionIsRejectedBeforeBlocksAreDecoded() {
        // A v2 note may use block shapes this build cannot parse. The version check must win,
        // otherwise a future note looks corrupt instead of "too new" and the user might
        // "repair" it by overwriting a file written by a newer Blot.
        let data = #"{"version":2,"blocks":[{"type":"video","src":"x"}]}"#.data(using: .utf8)!
        #expect(throws: NoteDecodeError.newerVersion(2)) {
            try Note.decoded(from: data)
        }
    }

    @Test func MalformedJSONIsRejected() {
        let data = Data("not json".utf8)
        #expect(throws: NoteDecodeError.self) {
            try Note.decoded(from: data)
        }
    }

    @Test func UnknownBlockTypeIsRejected() {
        let data = #"{"version":1,"blocks":[{"type":"video","src":"x"}]}"#.data(using: .utf8)!
        #expect(throws: NoteDecodeError.self) {
            try Note.decoded(from: data)
        }
    }
}
