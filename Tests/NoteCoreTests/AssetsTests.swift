import AppKit
import Testing
@testable import NoteCore

final class AssetsTests {
    @Test func HashIsStableSHA256Hex() {
        let hash = Assets.hash(of: Data("blot".utf8))
        #expect(hash.count == 64)
        #expect(hash.allSatisfy { "0123456789abcdef".contains($0) })
        #expect(Assets.hash(of: Data("blot".utf8)) == hash)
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
}

enum TestImages {
    static func solid(width: Int, height: Int) throws -> Data {
        let rep = NSBitmapImageRep(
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
        return rep.representation(using: .png, properties: [:])!
    }
}
