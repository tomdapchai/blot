import AppKit
import ImageIO
import NoteCore

/// Thumbnail store for the images of one note package.
///
/// Memory is bounded twice over: thumbnails are downsampled at decode time, so
/// a full-resolution bitmap never exists on the drawing path, and the cache is
/// limited both by entry count and by decoded pixels. The full-resolution asset
/// is read on demand for the overlay viewer and is never retained here.
public final class ImageCache {
    private let packageURL: URL
    private var thumbnails: [String: NSImage] = [:]
    private var order: [String] = []
    private var cachedPixels = 0
    /// Never more than this many entries are kept.
    private let limit: Int
    /// Decoded thumbnails cost 4 bytes per pixel. A 1600×800 screenshot is
    /// ~5 MB decoded, so 40 of them would be ~205 MB, well over the app's
    /// memory budget. The entry cap bounds the map; this bounds the pixels,
    /// which is what actually consumes memory. ~64 MB at 4 bytes/pixel.
    private let pixelBudget: Int
    public static let thumbnailPixelLimit: CGFloat = Assets.maxPixelDimension

    public init(packageURL: URL, limit: Int = 40, pixelBudget: Int = 16_000_000) {
        self.packageURL = packageURL
        self.limit = limit
        self.pixelBudget = pixelBudget
    }

    private func assetURL(hash: String) -> URL {
        let directory = packageURL.appendingPathComponent("assets")
        let name = Assets.existingFileName(for: hash, in: directory)
            ?? Assets.fileName(for: hash)
        return directory.appendingPathComponent(name)
    }

    public func thumbnail(hash: String) -> NSImage? {
        if let cached = thumbnails[hash] {
            touch(hash)
            return cached
        }
        guard let data = try? Data(contentsOf: assetURL(hash: hash)),
              let image = ImageCache.downsampled(data, maxPixel: ImageCache.thumbnailPixelLimit)
        else { return nil }
        thumbnails[hash] = image
        order.append(hash)
        cachedPixels += ImageCache.pixels(of: image)
        evictIfNeeded()
        return image
    }

    /// Full resolution, for the overlay viewer only. Nothing here is cached, so
    /// this cannot pin a full-size bitmap in memory.
    public func fullImage(hash: String) -> NSImage? {
        guard let data = try? Data(contentsOf: assetURL(hash: hash)) else { return nil }
        return NSImage(data: data)
    }

    private func touch(_ hash: String) {
        guard let index = order.firstIndex(of: hash) else { return }
        order.remove(at: index)
        order.append(hash)
    }

    private func evictIfNeeded() {
        // Always keep at least the thumbnail just loaded, even if it alone is
        // larger than the budget.
        while order.count > 1, order.count > limit || cachedPixels > pixelBudget {
            let evicted = order.removeFirst()
            if let image = thumbnails.removeValue(forKey: evicted) {
                cachedPixels -= ImageCache.pixels(of: image)
            }
        }
    }

    private static func pixels(of image: NSImage) -> Int {
        Int(image.size.width.rounded()) * Int(image.size.height.rounded())
    }

    static func downsampled(_ data: Data, maxPixel: CGFloat) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixel),
            // Do not let ImageIO keep the decoded source around: the point of
            // the downsample is that the full-size bitmap is never resident.
            kCGImageSourceShouldCache: false,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}
