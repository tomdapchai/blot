import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum Assets {
    /// Pasted images are stored for reading in a note, not as an archive of the
    /// original screen. 2048 px is above the widest text column at 2x, and keeps
    /// both disk and decode cost bounded.
    public static let maxPixelDimension: CGFloat = 2048

    /// Lossy quality for the compressed asset written on paste. HEIC at 0.8 is
    /// sharp enough for screenshot text and roughly 20x smaller than the PNG
    /// the pasteboard hands over.
    public static let compressionQuality: Double = 0.8

    public static func hash(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func fileName(for hash: String, fileExtension: String = "png") -> String {
        "\(hash).\(fileExtension)"
    }

    /// Extensions an asset may have on disk, newest first. Legacy notes keep
    /// their PNG assets; pasted images are HEIC.
    public static let assetExtensions = ["heic", "jpg", "jpeg", "png"]

    /// The name of an existing asset for `hash`, trying each extension the
    /// store has used. Nil when the asset is missing.
    public static func existingFileName(for hash: String, in directory: URL) -> String? {
        for ext in assetExtensions {
            let name = fileName(for: hash, fileExtension: ext)
            if FileManager.default.fileExists(
                atPath: directory.appendingPathComponent(name).path
            ) {
                return name
            }
        }
        return nil
    }

    /// The file extension matching the bytes' container format, for naming an
    /// asset written from raw image data.
    public static func fileExtension(for data: Data) -> String? {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            return "png"
        }
        if data.starts(with: [0xFF, 0xD8, 0xFF]) {
            return "jpg"
        }
        if data.count >= 12 {
            let bytes = [UInt8](data.prefix(12))
            let ftyp = bytes[4..<8].elementsEqual("ftyp".utf8)
            let brand = String(bytes: bytes[8..<12], encoding: .ascii) ?? ""
            if ftyp, ["heic", "heix", "hevc", "hevx", "heim", "heis", "hevm", "hevs", "mif1", "msf1"]
                .contains(brand) {
                return "heic"
            }
        }
        return nil
    }
}

public enum ImageCompressionError: Error {
    case notAnImage
    case encodeFailed
}

public enum ImageCompression {
    /// Re-encodes an image for note storage: downscaled to fit `maxDimension`
    /// on its longest side (orientation applied) and compressed as HEIC. A small
    /// image whose compressed form would be larger than the original is
    /// returned untouched.
    public static func compress(
        _ data: Data,
        maxDimension: CGFloat = Assets.maxPixelDimension,
        quality: Double = Assets.compressionQuality
    ) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Double,
              let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Double
        else {
            throw ImageCompressionError.notAnImage
        }

        let longest = max(pixelWidth, pixelHeight)
        let needsDownscale = longest > Double(maxDimension)
        // When no downscale is needed, ask for a thumbnail at the original's
        // longest side: that is the ImageIO way to get the image with its
        // orientation applied at full size. When it is needed, ImageIO caps the
        // longest side at maxDimension.
        let maxPixel = needsDownscale
            ? Int(maxDimension)
            : Int(ceil(longest))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageCompressionError.notAnImage
        }

        // HEIC keeps transparency and is far smaller than PNG for screenshots.
        if let heic = encode(image, as: .heic, quality: quality) {
            if needsDownscale || heic.count < data.count {
                return heic
            }
            return data
        }

        // HEIC unavailable or failed: JPEG for opaque images, PNG otherwise.
        let hasAlpha = properties[kCGImagePropertyHasAlpha] as? Bool ?? false
        if !hasAlpha, let jpeg = encode(image, as: .jpeg, quality: quality) {
            if needsDownscale || jpeg.count < data.count {
                return jpeg
            }
            return data
        }
        if let png = encode(image, as: .png, quality: nil) {
            return png
        }
        throw ImageCompressionError.encodeFailed
    }

    private static func encode(_ image: CGImage, as type: UTType, quality: Double?) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, type.identifier as CFString, 1, nil
        ) else { return nil }
        var properties: [CFString: Any] = [:]
        if let quality {
            properties[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination), output.length > 0 else { return nil }
        return output as Data
    }
}
