import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum Assets {
    public static let maxPixelDimension: CGFloat = 4000

    public static func hash(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func fileName(for hash: String) -> String {
        "\(hash).png"
    }
}

public enum DownscaleResult: Equatable {
    case unchanged(Data)
    case scaled(Data, pixelWidth: Int, pixelHeight: Int)
}

public enum ImageDownscaleError: Error {
    case notAnImage
    case encodeFailed
}

public enum ImageDownscale {
    /// Returns the image untouched when it already fits, otherwise a PNG no larger than
    /// `maxDimension` on its longest side, aspect ratio and orientation preserved.
    /// The returned pixel dimensions are read back from the thumbnail that was actually
    /// encoded, so they always describe the bytes in `.scaled`.
    public static func fit(_ data: Data, maxDimension: CGFloat) throws -> DownscaleResult {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Double,
              let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Double
        else {
            throw ImageDownscaleError.notAnImage
        }

        let longest = max(pixelWidth, pixelHeight)
        guard longest > Double(maxDimension) else {
            return .unchanged(data)
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension),
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageDownscaleError.notAnImage
        }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 1, nil
        ) else {
            throw ImageDownscaleError.encodeFailed
        }
        CGImageDestinationAddImage(destination, thumbnail, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageDownscaleError.encodeFailed
        }

        return .scaled(
            output as Data,
            pixelWidth: thumbnail.width,
            pixelHeight: thumbnail.height
        )
    }
}
