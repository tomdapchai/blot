import AppKit
import NoteCore
import Testing
@testable import BlotKit

final class ImageCacheTests {
    private var root: URL!

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("blot-cache-\(UUID().uuidString)")
        let package = try NotePackage.create(at: root.appendingPathComponent("N.note"))
        let png = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 3000, pixelsHigh: 1500,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!.representation(using: .png, properties: [:])!
        try package.writeAsset(png)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func ThumbnailIsDownsampledButFullImageIsNot() throws {
        let packageURL = root.appendingPathComponent("N.note")
        let package = try NotePackage(url: packageURL)
        let assetName = try #require(
            FileManager.default.contentsOfDirectory(atPath: package.assetsURL.path).first
        )
        let hash = assetName.replacingOccurrences(of: ".png", with: "")

        let cache = ImageCache(packageURL: packageURL)
        let thumbnail = try #require(cache.thumbnail(hash: hash))
        #expect(max(thumbnail.size.width, thumbnail.size.height) <= 1600)

        let full = try #require(cache.fullImage(hash: hash))
        #expect(max(full.size.width, full.size.height) > 1600)
    }

    @Test func MissingHashReturnsNil() {
        let cache = ImageCache(packageURL: root.appendingPathComponent("N.note"))
        #expect(cache.thumbnail(hash: "does-not-exist") == nil)
        #expect(cache.fullImage(hash: "does-not-exist") == nil)
    }

    @Test func ThumbnailIsCached() throws {
        let packageURL = root.appendingPathComponent("N.note")
        let package = try NotePackage(url: packageURL)
        let assetName = try #require(
            FileManager.default.contentsOfDirectory(atPath: package.assetsURL.path).first
        )
        let hash = assetName.replacingOccurrences(of: ".png", with: "")

        let cache = ImageCache(packageURL: packageURL)
        let first = cache.thumbnail(hash: hash)
        // Delete the file underneath: a cached thumbnail must still resolve.
        try FileManager.default.removeItem(at: package.assetURL(for: hash))
        #expect(first != nil)
        #expect(cache.thumbnail(hash: hash) != nil)
    }
}
