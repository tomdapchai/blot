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
        #expect(max(thumbnail.size.width, thumbnail.size.height) <= Assets.maxPixelDimension)

        let full = try #require(cache.fullImage(hash: hash))
        #expect(max(full.size.width, full.size.height) > Assets.maxPixelDimension)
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

    @Test func CacheEvictsOldestEntry() throws {
        let packageURL = root.appendingPathComponent("N.note")
        let package = try NotePackage(url: packageURL)

        func png(width: Int) -> Data {
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 10,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0
            )!.representation(using: .png, properties: [:])!
        }
        let a = try package.writeAsset(png(width: 10))
        let b = try package.writeAsset(png(width: 11))
        let c = try package.writeAsset(png(width: 12))

        let cache = ImageCache(packageURL: packageURL, limit: 2, pixelBudget: 100_000_000)
        _ = try #require(cache.thumbnail(hash: a))
        _ = try #require(cache.thumbnail(hash: b))
        _ = try #require(cache.thumbnail(hash: c))

        // `a` was the oldest entry. Deleting its file proves it was not served
        // from memory: an evicted thumbnail has to go back to disk and fails.
        try FileManager.default.removeItem(at: package.assetURL(for: a))
        #expect(cache.thumbnail(hash: a) == nil)
        #expect(cache.thumbnail(hash: c) != nil)
    }
}
