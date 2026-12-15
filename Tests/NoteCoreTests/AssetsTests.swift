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

    @Test func DownscaleLeavesSmallPNGAlone() throws {
        let png = try TestImages.solid(width: 100, height: 50)
        switch try ImageDownscale.fit(png, maxDimension: 4000) {
        case .unchanged(let data):
            #expect(data == png)
        case .scaled:
            Issue.record("small image should not be scaled")
        }
    }

    @Test func DownscaleShrinksLargePNGPreservingAspect() throws {
        let png = try TestImages.solid(width: 5000, height: 2500)
        switch try ImageDownscale.fit(png, maxDimension: 4000) {
        case .unchanged:
            Issue.record("large image should be scaled")
        case .scaled(let data, let width, let height):
            #expect(width == 4000)
            #expect(height == 2000)
            #expect(!(data.isEmpty))
        }
    }

    @Test func DownscaledPNGReallyIsFourThousandPixelsWide() throws {
        let png = try TestImages.solid(width: 5000, height: 2500)
        guard case .scaled(let data, _, _) = try ImageDownscale.fit(png, maxDimension: 4000) else {
            Issue.record("expected a scaled result")
            return
        }
        let rep = try #require(NSBitmapImageRep(data: data))
        #expect(rep.pixelsWide == 4000)
        #expect(rep.pixelsHigh == 2000)
    }

    @Test func ReportedDimensionsMatchTheRotatedThumbnail() throws {
        // A rotated source is the case that separates "reported the dimensions we computed
        // from the stored pixels" from "reported the thumbnail ImageIO actually produced".
        // Orientation 6 transposes it, so the stored 5000x2500 becomes 2000x4000 on disk.
        let jpeg = try TestImages.rotated(width: 5000, height: 2500, orientation: 6)
        guard case .scaled(let data, let width, let height) = try ImageDownscale.fit(jpeg, maxDimension: 4000) else {
            Issue.record("expected a scaled result")
            return
        }
        let rep = try #require(NSBitmapImageRep(data: data))
        #expect(width == rep.pixelsWide)
        #expect(height == rep.pixelsHigh)
        #expect(rep.pixelsWide == 2000)
        #expect(rep.pixelsHigh == 4000)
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
