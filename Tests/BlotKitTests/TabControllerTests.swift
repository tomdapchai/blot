import AppKit
import NoteCore
import Testing
@testable import BlotKit

@MainActor
final class TabControllerTests {
    private var root: URL!

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("blot-tab-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeTab(text: String = "") throws -> TabController {
        let package = try NotePackage.create(at: root.appendingPathComponent("N.note"))
        let tab = TabController(package: package, fontSize: 13, readOnly: false)
        tab.load()
        if !text.isEmpty {
            tab.textView.string = text
        }
        return tab
    }

    @Test func LoadPutsNoteTextInTextView() throws {
        let package = try NotePackage.create(at: root.appendingPathComponent("N.note"))
        try package.save(Note(blocks: [.text("hello\n")]))
        let tab = TabController(package: package, fontSize: 13, readOnly: false)
        tab.load()
        #expect(tab.textView.string == "hello\n")
    }

    @Test func SaveNowPersistsEdits() throws {
        let tab = try makeTab(text: "edited")
        tab.saveNow()
        #expect(try tab.package.load().note.blocks == [.text("edited")])
    }

    @Test func StoredImageIsDownscaledAndWrittenAsAsset() throws {
        let tab = try makeTab()
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 5000, pixelsHigh: 2500,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        let png = rep.representation(using: .png, properties: [:])!

        let hash = try #require(tab.editor(tab.textView, storeImage: png))

        // A paste is two steps: the delegate stores the asset, then the editor
        // inserts the attachment. Only then can the note on disk reference the
        // new file, and only then is the asset safe from garbage collection.
        tab.textView.insertImageAttachment(hash: hash, width: nil)

        #expect(tab.package.assetExists(hash: hash))
        let reloaded = try tab.package.load().note
        #expect(reloaded.imageHashes == [hash])
        let data = try tab.package.assetData(hash: hash)
        let size = ImageDownscaleResultSize.measure(data)
        #expect(max(size.0, size.1) == 4000)
    }

    /// The real gesture: paste an image and, without waiting for the autosave
    /// debounce, the note on disk both references the asset and still has it.
    @Test func PastedImageIsOnDiskImmediatelyAndOnlyOnce() throws {
        let tab = try makeTab()
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 200,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("blot-tab-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setData(rep.representation(using: .png, properties: [:])!, forType: .png)
        tab.textView.pasteboard = pasteboard

        tab.textView.paste(nil)

        let hashes = try tab.package.load().note.imageHashes
        let hash = try #require(hashes.first)
        #expect(hashes == [hash])
        #expect(tab.package.assetExists(hash: hash))
    }

    @Test func ReadOnlyTabDoesNotWrite() throws {
        let package = try NotePackage.create(at: root.appendingPathComponent("RO.note"))
        try package.save(Note(blocks: [.text("keep")]))
        let tab = TabController(package: package, fontSize: 13, readOnly: true)
        tab.load()
        tab.textView.string = "changed"
        tab.saveNow()
        #expect(try package.load().note.blocks == [.text("keep")])
        #expect(!(tab.textView.isEditable))
    }

    /// A read-only note is never modified, and that includes its package: an
    /// asset the note could never reference must not be written either.
    @Test func ReadOnlyTabRefusesToStoreImages() throws {
        let package = try NotePackage.create(at: root.appendingPathComponent("RO.note"))
        try package.save(Note(blocks: [.text("keep")]))
        let tab = TabController(package: package, fontSize: 13, readOnly: true)
        tab.load()
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        let png = rep.representation(using: .png, properties: [:])!

        #expect(tab.editor(tab.textView, storeImage: png) == nil)
        let assets = try FileManager.default.contentsOfDirectory(atPath: package.assetsURL.path)
        #expect(assets.isEmpty)
    }

    @Test func RestoreClampsStateToAShorterDocument() throws {
        let tab = try makeTab(text: "ab")
        tab.restore(state: TabState(
            path: tab.package.url.path,
            caret: 99,
            selectionLength: 99,
            scrollX: 0,
            scrollY: 0,
            fontSize: 13
        ))
        #expect(tab.textView.selectedRange() == NSRange(location: 2, length: 0))
    }

    @Test func RestoreClampsNegativeValues() throws {
        let tab = try makeTab(text: "abc")
        tab.restore(state: TabState(
            path: tab.package.url.path,
            caret: -5,
            selectionLength: -3,
            scrollX: 0,
            scrollY: 0,
            fontSize: 13
        ))
        #expect(tab.textView.selectedRange() == NSRange(location: 0, length: 0))
    }

    /// A save that fails is reported to the window and reported as failed, so
    /// the autosaver keeps the note dirty instead of pretending it was written.
    @Test func FailedSaveIsReported() throws {
        let tab = try makeTab(text: "a")
        var message: String?
        tab.onSaveError = { message = $0 }

        // The note loaded fine, then the content on disk became unreadable, so
        // the package refuses to write over it.
        try Data("not a note".utf8).write(to: tab.package.contentURL)

        #expect(tab.saveNow() == false)
        #expect(message?.hasPrefix("Could not save this note:") == true)
    }

    @Test func StateRoundTrip() throws {
        let tab = try makeTab(text: "abcdef")
        tab.textView.setSelectedRange(NSRange(location: 2, length: 3))
        tab.fontSize = 18
        let state = tab.captureState()
        #expect(state.path == tab.package.url.path)
        #expect(state.caret == 2)
        #expect(state.selectionLength == 3)
        #expect(state.fontSize == 18)
    }
}

private enum ImageDownscaleResultSize {
    static func measure(_ data: Data) -> (Int, Int) {
        guard let rep = NSBitmapImageRep(data: data) else { return (0, 0) }
        return (rep.pixelsWide, rep.pixelsHigh)
    }
}
