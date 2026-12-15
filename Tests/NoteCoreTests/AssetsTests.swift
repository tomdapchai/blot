import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import NoteCore

final class AssetsTests {
    @Test func HashIsStableSHA256Hex() {
        let hash = Assets.hash(of: Data("blot".utf8))
        #expect(hash.count == 64)
        #expect(hash.allSatisfy { "0123456789abcdef".contains($0) })
        #expect(Assets.hash(of: Data("blot".utf8)) == hash)
        #expect(hash == "08e4643a2789e07298ccf0db5cb98e3185f54cee5d065b46b5652be4dd355900")
    }

    @Test func DifferentDataDifferentHash() {
        #expect(Assets.hash(of: Data("a".utf8)) != Assets.hash(of: Data("b".utf8)))
    }

    @Test func FileNameAppendsPNG() {
        #expect(Assets.fileName(for: "abc") == "abc.png")
    }

    @Test func FileNameKeepsRequestedExtension() {
        #expect(Assets.fileName(for: "abc", fileExtension: "heic") == "abc.heic")
    }

    @Test func RecognisesAssetContainersFromBytes() throws {
        let png = try TestImages.solid(width: 10, height: 10)
        #expect(Assets.fileExtension(for: png) == "png")
        let jpeg = try TestImages.rotated(width: 10, height: 10, orientation: 1)
        #expect(Assets.fileExtension(for: jpeg) == "jpg")
        let noisy = try TestImages.gradient(width: 800, height: 600)
        let compressed = try ImageCompression.compress(noisy)
        #expect(Assets.fileExtension(for: compressed) == "heic")
        #expect(compressed.count < noisy.count)
    }

    @Test func CompressionKeepsTinySimplePNGWhenCompressedWouldBeLarger() throws {
        let png = try TestImages.solid(width: 100, height: 50)
        let result = try ImageCompression.compress(png, maxDimension: 2048)
        #expect(result == png)
    }

    @Test func CompressionShrinksLargeImagePreservingAspect() throws {
        let png = try TestImages.solid(width: 5000, height: 2500)
        let data = try ImageCompression.compress(png, maxDimension: 2048)
        let rep = try #require(NSBitmapImageRep(data: data))
        #expect(rep.pixelsWide == 2048)
        #expect(rep.pixelsHigh == 1024)
        #expect(data.count < png.count)
    }

    @Test func CompressionReportsRotatedDimensions() throws {
        // Orientation 6 transposes the stored 5000x2500; compression applies the
        // rotation before capping the longest side at 2048.
        let jpeg = try TestImages.rotated(width: 5000, height: 2500, orientation: 6)
        let data = try ImageCompression.compress(jpeg, maxDimension: 2048)
        let rep = try #require(NSBitmapImageRep(data: data))
        #expect(rep.pixelsWide == 1024)
        #expect(rep.pixelsHigh == 2048)
    }

    @Test func CompressionPreservesTransparency() throws {
        let transparent = try TestImages.transparentHalf(width: 300, height: 300)
        let data = try ImageCompression.compress(transparent, maxDimension: 2048)
        let rep = try #require(NSBitmapImageRep(data: data))
        #expect(rep.pixelsWide == 300)
        #expect(rep.hasAlpha)
        let left = try #require(rep.colorAt(x: 50, y: 150))
        let right = try #require(rep.colorAt(x: 250, y: 150))
        #expect(left.alphaComponent > 0.9)
        #expect(right.alphaComponent < 0.1)
    }

    @Test func CompressionRejectsNonImageData() {
        #expect(throws: ImageCompressionError.self) {
            try ImageCompression.compress(Data("not an image".utf8))
        }
    }
}

enum TestImages {
    static func solid(width: Int, height: Int) throws -> Data {
        let rep = bitmap(width: width, height: height)
        return rep.representation(using: .png, properties: [:])!
    }

    /// JPEG with an EXIF orientation tag, which PNG cannot carry. Orientation 6 rotates
    /// the pixels 90° clockwise for display, so the stored aspect is transposed.
    static func rotated(width: Int, height: Int, orientation: Int) throws -> Data {
        let image = try #require(bitmap(width: width, height: height).cgImage)
        let output = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        try #require(CGImageDestinationFinalize(destination))
        return output as Data
    }

    static func gradient(width: Int, height: Int) throws -> Data {
        let rep = bitmap(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for x in stride(from: 0, to: width, by: 4) {
            for y in stride(from: 0, to: height, by: 4) {
                NSColor(
                    calibratedRed: CGFloat(x % 251) / 251,
                    green: CGFloat(y % 241) / 241,
                    blue: CGFloat((x + y) % 239) / 239,
                    alpha: 1
                ).setFill()
                NSRect(x: x, y: y, width: 4, height: 4).fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }

    static func transparentHalf(width: Int, height: Int) throws -> Data {
        let rep = bitmap(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: width / 2, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }

    private static func bitmap(width: Int, height: Int) -> NSBitmapImageRep {
        NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
    }
}
