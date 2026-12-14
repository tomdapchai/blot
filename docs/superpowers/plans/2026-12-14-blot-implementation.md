# Blot Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a macOS note editor with NotepadNext's feel that stores pasted screenshots inline in each note and autosaves everything with no save step.

**Architecture:** A Foundation-only `NoteCore` library owns the note model, the `.note` package format, atomic saving, and text transforms. A `BlotKit` AppKit library owns the text view, image attachments, tabs and window. A five-line executable wires them together, and `build.sh` assembles the `.app` bundle with `swiftc`/SwiftPM — no Xcode IDE required.

**Tech Stack:** Swift 5.9, AppKit, SwiftPM, CryptoKit, ImageIO, swift-testing.

**Spec:** `docs/superpowers/specs/2026-12-14-blot-design.md`

## Global Constraints

- Platform floor: macOS 14.0 (`.macOS(.v14)`).
- No third-party dependencies. System frameworks only (Foundation, AppKit, CryptoKit, CoreGraphics, ImageIO, UniformTypeIdentifiers).
- No SwiftUI, no `NSVisualEffectView`, no animation: `NSWindow.animationBehavior = .none`, no fades, no sheets for the image viewer.
- `NoteCore` must not `import AppKit` or `import Cocoa`. `BlotKit` must not be imported by `NoteCore`.
- Text view must have these disabled: smart quotes, smart dashes, text replacement, automatic spelling correction, link detection, smart insert/delete, continuous spell checking, grammar checking.
- Every save writes `content.tmp`, syncs it, then renames it over `content`.
- Notes live in `~/Library/Application Support/Blot/Notes` unless Preferences overrides it.
- Bundle target under 3 MB; cold launch under 150 ms.
- Test framework is swift-testing (`import Testing`, `@Test`, `#expect`); tests run with `./test.sh`, never bare `swift test` (XCTest is not installed with Command Line Tools).
- Commit after every task.
- UI verification uses Cap: `cap targets windows --json` to find the Blot window id, then `cap screenshot --window <id> --path <file>.png --json`. Requires Screen Recording permission for Cap; capture only the Blot window, never the whole screen. Save snapshots under `.superpowers/sdd/snapshots/`. Trust an actual window capture over `cap doctor --json`, which reports `screenRecording: denied` on this machine even when captures succeed.

---

### Task 1: Project skeleton and runnable empty window

**Files:**
- Create: `Package.swift`
- Create: `Sources/NoteCore/NoteCore.swift`
- Create: `Sources/BlotKit/Theme.swift`
- Create: `Sources/blot/main.swift`
- Create: `Resources/Info.plist`
- Create: `build.sh`
- Create: `test.sh`
- Create: `Tests/NoteCoreTests/SmokeTests.swift`
- Create: `Tests/BlotKitTests/SmokeTests.swift`
- Create: `.gitignore`

**Interfaces:**
- Consumes: nothing.
- Produces: `NoteCore` module with `public let noteCoreVersion: String`; `Theme` with `public static let editorFontSize: CGFloat = 13`; a `Blot.app` bundle that opens an empty window.

- [ ] **Step 1: Write `Package.swift`**

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Blot",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NoteCore"),
        .target(name: "BlotKit", dependencies: ["NoteCore"]),
        .executableTarget(name: "blot", dependencies: ["BlotKit"]),
        .testTarget(name: "NoteCoreTests", dependencies: ["NoteCore"]),
        .testTarget(name: "BlotKitTests", dependencies: ["BlotKit"]),
    ]
)
```

- [ ] **Step 2: Write `.gitignore`**

```
.build/
*.app/
.DS_Store
```

- [ ] **Step 3: Write the smoke test**

```swift
import Testing
@testable import NoteCore

final class SmokeTests {
    @Test func VersionIsExposed() {
        #expect(noteCoreVersion == "0.1.0")
    }
}
```

- [ ] **Step 4: Add a placeholder test for the second test target**

SwiftPM errors when a declared test target has no sources, so
`Tests/BlotKitTests/SmokeTests.swift` must exist from the start:

```swift
import Testing
@testable import BlotKit

final class BlotKitSmokeTests {
    @Test func EditorFontSizeIsThirteen() {
        #expect(Theme.editorFontSize == 13)
    }
}
```

- [ ] **Step 5: Run the test to verify it fails**

Run: `./test.sh --filter SmokeTests`
Expected: FAIL — `cannot find 'noteCoreVersion' in scope`.

- [ ] **Step 6: Write `Sources/NoteCore/NoteCore.swift`**

```swift
public let noteCoreVersion = "0.1.0"
```

- [ ] **Step 7: Write `Sources/BlotKit/Theme.swift`**

```swift
import AppKit

public enum Theme {
    public static let editorFontSize: CGFloat = 13
    public static let tabStripHeight: CGFloat = 28
    public static let textInset: CGFloat = 8

    public static func editorFont(size: CGFloat, monospaced: Bool) -> NSFont {
        if monospaced {
            return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        }
        return NSFont.systemFont(ofSize: size)
    }

    public static func textColor() -> NSColor { .textColor }
    public static func backgroundColor() -> NSColor { .textBackgroundColor }
}
```

- [ ] **Step 8: Write `Sources/blot/main.swift`**

```swift
import AppKit
import BlotKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
```

- [ ] **Step 9: Write a minimal `AppDelegate` in `BlotKit` so the build in step 10 compiles**

Create `Sources/BlotKit/AppDelegate.swift`:

```swift
import AppKit

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowController: NSWindowController?

    public override init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.animationBehavior = .none
        window.title = "Blot"
        window.center()
        let controller = NSWindowController(window: window)
        controller.showWindow(nil)
        windowController = controller
        NSApp.activate(ignoringOtherApps: true)
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
```

- [ ] **Step 10: Build and run the app**

Run: `swift build -c release`
Expected: `Build complete!`

- [ ] **Step 11: Write `Resources/Info.plist`**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Blot</string>
    <key>CFBundleIdentifier</key>
    <string>com.tamvo.blot</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Blot</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>UTExportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>com.tamvo.blot.note</string>
            <key>UTTypeDescription</key>
            <string>Blot Note</string>
            <key>UTTypeConformsTo</key>
            <array>
                <string>com.apple.package</string>
            </array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>note</string>
                </array>
            </dict>
        </dict>
    </array>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Blot Note</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Owner</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>com.tamvo.blot.note</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
```

- [ ] **Step 12: Write `build.sh`**

```sh
#!/bin/sh
set -eu

cd "$(dirname "$0")"

swift build -c release --product blot

APP="Blot.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$(swift build -c release --product blot --show-bin-path)/blot" "$APP/Contents/MacOS/Blot"
cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Built $APP"
```

- [ ] **Step 13: Make it executable and build the bundle**

Run: `chmod +x build.sh && ./build.sh && open Blot.app`
Expected: an empty 900×600 window titled "Blot" appears.

- [ ] **Step 14: Commit**

```bash
git add -A
git commit -m "chore: project skeleton with runnable empty window"
```

---

### Task 2: Note model and JSON codec

**Files:**
- Create: `Sources/NoteCore/Note.swift`
- Create: `Tests/NoteCoreTests/NoteTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `public enum Block: Equatable, Sendable { case text(String); case image(hash: String, width: Double?) }`
  - `public struct Note: Equatable, Sendable { public static let currentVersion: Int; public var blocks: [Block]; public init(blocks:); public var textLength: Int; public var imageHashes: [String] }`
  - `public enum NoteDecodeError: Error, Equatable { case newerVersion(Int); case malformed(String) }`
  - `public extension Note { func encoded() throws -> Data; static func decoded(from: Data) throws -> Note }`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import NoteCore

final class NoteTests {
    @Test func RoundTripPreservesTextExactly() throws {
        let text = "xin chào 👋\n\ttabbed line\n  spaces\n"
        let note = Note(blocks: [.text(text)])
        let decoded = try Note.decoded(from: note.encoded())
        #expect(decoded == note)
    }

    @Test func RoundTripWithImagesBetweenText() throws {
        let note = Note(blocks: [
            .text("before\n"),
            .image(hash: "abc123", width: nil),
            .image(hash: "def456", width: 640),
            .text("after\n"),
        ])
        let decoded = try Note.decoded(from: note.encoded())
        #expect(decoded == note)
    }

    @Test func EncodedShapeIsReadableJSON() throws {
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

    @Test func NilWidthOmitsKeyOrWritesNull() throws {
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
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter NoteTests`
Expected: FAIL — `cannot find 'Note' in scope`.

- [ ] **Step 3: Write `Sources/NoteCore/Note.swift`**

```swift
import Foundation

public enum Block: Equatable, Sendable {
    case text(String)
    case image(hash: String, width: Double?)
}

public enum NoteDecodeError: Error, Equatable {
    case newerVersion(Int)
    case malformed(String)
}

public struct Note: Equatable, Sendable {
    public static let currentVersion = 1
    public var blocks: [Block]

    public init(blocks: [Block]) {
        self.blocks = blocks
    }

    public var textLength: Int {
        blocks.reduce(0) { total, block in
            if case .text(let value) = block { return total + value.count }
            return total
        }
    }

    public var imageHashes: [String] {
        blocks.compactMap { block in
            if case .image(let hash, _) = block { return hash }
            return nil
        }
    }
}

// MARK: - Wire format

private struct WireNote: Codable {
    var version: Int
    var blocks: [WireBlock]
}

private enum WireBlock: Codable {
    case text(String)
    case image(hash: String, width: Double?)

    private enum CodingKeys: String, CodingKey {
        case type, text, hash, width
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "text":
            self = .text(try container.decode(String.self, forKey: .text))
        case "image":
            self = .image(
                hash: try container.decode(String.self, forKey: .hash),
                width: try container.decodeIfPresent(Double.self, forKey: .width)
            )
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "unknown block type \(type)"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let value):
            try container.encode("text", forKey: .type)
            try container.encode(value, forKey: .text)
        case .image(let hash, let width):
            try container.encode("image", forKey: .type)
            try container.encode(hash, forKey: .hash)
            try container.encode(width, forKey: .width)
        }
    }
}

public extension Note {
    func encoded() throws -> Data {
        let wire = WireNote(
            version: Note.currentVersion,
            blocks: blocks.map { block in
                switch block {
                case .text(let value): return .text(value)
                case .image(let hash, let width): return .image(hash: hash, width: width)
                }
            }
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(wire)
    }

    static func decoded(from data: Data) throws -> Note {
        let wire: WireNote
        do {
            wire = try JSONDecoder().decode(WireNote.self, from: data)
        } catch {
            throw NoteDecodeError.malformed(String(describing: error))
        }
        if wire.version > Note.currentVersion {
            throw NoteDecodeError.newerVersion(wire.version)
        }
        return Note(blocks: wire.blocks.map { block in
            switch block {
            case .text(let value): return .text(value)
            case .image(let hash, let width): return .image(hash: hash, width: width)
            }
        })
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./test.sh --filter NoteTests`
Expected: PASS, 9 tests.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat(NoteCore): note model and JSON codec"
```

---

### Task 3: Asset hashing and image downscaling

**Files:**
- Create: `Sources/NoteCore/Assets.swift`
- Create: `Tests/NoteCoreTests/AssetsTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `public enum Assets { public static func hash(of data: Data) -> String; public static func fileName(for hash: String) -> String; public static let maxPixelDimension: CGFloat }`
  - `public enum DownscaleResult: Equatable { case unchanged(Data); case scaled(Data, pixelWidth: Int, pixelHeight: Int) }`
  - `public enum ImageDownscale { public static func fit(_ data: Data, maxDimension: CGFloat) throws -> DownscaleResult }`

- [ ] **Step 1: Write the failing tests**

```swift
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
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter AssetsTests`
Expected: FAIL — `cannot find 'Assets' in scope`.

- [ ] **Step 3: Write `Sources/NoteCore/Assets.swift`**

```swift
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
    /// Returns the image untouched when it already fits, otherwise a PNG whose
    /// longest side equals `maxDimension`, aspect ratio preserved.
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

        let scale = Double(maxDimension) / longest
        let targetWidth = max(1, Int((pixelWidth * scale).rounded()))
        let targetHeight = max(1, Int((pixelHeight * scale).rounded()))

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

        return .scaled(output as Data, pixelWidth: targetWidth, pixelHeight: targetHeight)
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./test.sh --filter AssetsTests`
Expected: PASS, 5 tests.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat(NoteCore): asset hashing and image downscaling"
```

---

### Task 4: NotePackage — atomic save, load, shrink guard, orphan GC

**Files:**
- Create: `Sources/NoteCore/NotePackage.swift`
- Create: `Tests/NoteCoreTests/NotePackageTests.swift`

**Interfaces:**
- Consumes: `Note`, `Block`, `NoteDecodeError`, `Assets` from tasks 2–3.
- Produces:
  - `public struct NotePackage: Sendable { public let url: URL; public init(url: URL) throws; public var contentURL: URL; public var backupURL: URL; public var assetsURL: URL; public var name: String }`
  - `public enum ReadOnlyReason: Equatable, Sendable { case newerVersion(Int); case corrupt }`
  - `public struct LoadedNote: Sendable { public var note: Note; public var readOnly: ReadOnlyReason?; public var banner: String? }`
  - `public func load() throws -> LoadedNote`
  - `public func save(_ note: Note) throws`
  - `public func writeAsset(_ data: Data) throws -> String`
  - `public func assetData(hash: String) throws -> Data`
  - `public func assetExists(hash: String) -> Bool`
  - `public static func create(at url: URL) throws -> NotePackage`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import NoteCore

final class NotePackageTests {
    private var root: URL!

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("blot-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private func makePackage(name: String = "Test.note") throws -> NotePackage {
        try NotePackage.create(at: root.appendingPathComponent(name))
    }

    @Test func CreateMakesPackageDirectory() throws {
        let package = try makePackage()
        #expect(FileManager.default.fileExists(atPath: package.url.path))
        #expect(package.name == "Test")
        #expect(package.url.pathExtension == "note")
    }

    @Test func LoadOfEmptyPackageReturnsEmptyNote() throws {
        let package = try makePackage()
        let loaded = try package.load()
        #expect(loaded.note.blocks == [])
        #expect(loaded.readOnly == nil)
    }

    @Test func SaveThenLoadRoundTrips() throws {
        let package = try makePackage()
        let note = Note(blocks: [.text("hello\n"), .image(hash: "x", width: 300)])
        try package.save(note)
        #expect(try package.load().note == note)
    }

    @Test func SaveWritesNoTemporaryFile() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text("a")]))
        let names = try FileManager.default.contentsOfDirectory(atPath: package.url.path)
        #expect(names.sorted() == ["assets", "content"])
    }

    @Test func SaveIsAtomicWhenDirectoryIsReadOnly() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text("original")]))
        let before = try Data(contentsOf: package.contentURL)

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: package.url.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: package.url.path)
        }

        #expect(throws: (any Error).self) {
            try package.save(Note(blocks: [.text("replacement")]))
        }
        #expect(try Data(contentsOf: package.contentURL) == before)
    }

    @Test func ShrinkGuardWritesBackup() throws {
        let package = try makePackage()
        let long = String(repeating: "a", count: 2000)
        try package.save(Note(blocks: [.text(long)]))
        try package.save(Note(blocks: [.text("tiny")]))
        #expect(FileManager.default.fileExists(atPath: package.backupURL.path))
        let backup = try Note.decoded(from: Data(contentsOf: package.backupURL))
        #expect(backup.blocks == [.text(long)])
    }

    @Test func ShrinkGuardIgnoresSmallReductions() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text(String(repeating: "a", count: 1000))]))
        try package.save(Note(blocks: [.text(String(repeating: "a", count: 900))]))
        #expect(!(FileManager.default.fileExists(atPath: package.backupURL.path)))
    }

    @Test func ShrinkGuardIgnoresShrinkBelowCharacterThreshold() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text(String(repeating: "a", count: 400))]))
        try package.save(Note(blocks: [.text("")]))
        #expect(!(FileManager.default.fileExists(atPath: package.backupURL.path)))
    }

    @Test func WriteAssetIsContentAddressedAndIdempotent() throws {
        let package = try makePackage()
        let data = Data("png-bytes".utf8)
        let first = try package.writeAsset(data)
        let second = try package.writeAsset(data)
        #expect(first == second)
        #expect(try package.assetData(hash: first) == data)
        let listing = try FileManager.default.contentsOfDirectory(atPath: package.assetsURL.path)
        #expect(listing == ["\(first).png"])
    }

    @Test func SaveGarbageCollectsUnreferencedAssets() throws {
        let package = try makePackage()
        let kept = try package.writeAsset(Data("kept".utf8))
        let orphan = try package.writeAsset(Data("orphan".utf8))
        try package.save(Note(blocks: [.text("x"), .image(hash: kept, width: nil)]))
        #expect(package.assetExists(hash: kept))
        #expect(!(package.assetExists(hash: orphan)))
    }

    @Test func GCIsSkippedWhenSaveFails() throws {
        let package = try makePackage()
        let kept = try package.writeAsset(Data("kept".utf8))
        let orphan = try package.writeAsset(Data("orphan".utf8))
        try package.save(Note(blocks: [.image(hash: kept, width: nil)]))

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: package.url.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: package.url.path)
        }
        #expect(throws: (any Error).self) {
            try package.save(Note(blocks: [.text("no images now")]))
        }
        #expect(package.assetExists(hash: orphan))
    }

    @Test func CorruptContentFallsBackToBackup() throws {
        let package = try makePackage()
        try package.save(Note(blocks: [.text("good")]))
        try package.save(Note(blocks: [.text("good")]))
        let backupData = try Data(contentsOf: package.contentURL)
        try backupData.write(to: package.backupURL)
        try Data("{ broken".utf8).write(to: package.contentURL)

        let loaded = try package.load()
        #expect(loaded.note.blocks == [.text("good")])
        #expect(loaded.banner != nil)
    }

    @Test func CorruptContentWithoutBackupOpensEmptyReadOnly() throws {
        let package = try makePackage()
        try Data("{ broken".utf8).write(to: package.contentURL)
        let loaded = try package.load()
        #expect(loaded.readOnly == .corrupt)
        #expect(loaded.note.blocks == [])
    }

    @Test func NewerVersionOpensReadOnly() throws {
        let package = try makePackage()
        try #"{"version":2,"blocks":[{"type":"text","text":"future"}]}"#
            .data(using: .utf8)!
            .write(to: package.contentURL)
        let loaded = try package.load()
        #expect(loaded.readOnly == .newerVersion(2))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter NotePackageTests`
Expected: FAIL — `cannot find 'NotePackage' in scope`.

- [ ] **Step 3: Write `Sources/NoteCore/NotePackage.swift`**

```swift
import Foundation

public enum ReadOnlyReason: Equatable, Sendable {
    case newerVersion(Int)
    case corrupt
}

public struct LoadedNote: Sendable {
    public var note: Note
    public var readOnly: ReadOnlyReason?
    public var banner: String?

    public init(note: Note, readOnly: ReadOnlyReason? = nil, banner: String? = nil) {
        self.note = note
        self.readOnly = readOnly
        self.banner = banner
    }
}

public enum NotePackageError: Error {
    case notADirectory(URL)
    case assetMissing(String)
}

public struct NotePackage: Sendable {
    public let url: URL

    public init(url: URL) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw NotePackageError.notADirectory(url)
        }
        self.url = url
    }

    public static func create(at url: URL) throws -> NotePackage {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: url.appendingPathComponent("assets"),
            withIntermediateDirectories: true
        )
        return try NotePackage(url: url)
    }

    public var name: String {
        url.deletingPathExtension().lastPathComponent
    }

    public var contentURL: URL { url.appendingPathComponent("content") }
    public var backupURL: URL { url.appendingPathComponent("content.bak") }
    public var assetsURL: URL { url.appendingPathComponent("assets") }

    public func assetExists(hash: String) -> Bool {
        FileManager.default.fileExists(atPath: assetURL(for: hash).path)
    }

    public func assetURL(for hash: String) -> URL {
        assetsURL.appendingPathComponent(Assets.fileName(for: hash))
    }

    // MARK: - Load

    public func load() throws -> LoadedNote {
        let data = try Data(contentsOf: contentURL)
        do {
            return LoadedNote(note: try Note.decoded(from: data))
        } catch NoteDecodeError.newerVersion(let version) {
            let salvaged = (try? Note.decodedIgnoringVersion(from: data)) ?? Note(blocks: [])
            return LoadedNote(
                note: salvaged,
                readOnly: .newerVersion(version),
                banner: "This note was written by a newer version of Blot."
            )
        } catch {
            if let backup = try? Data(contentsOf: backupURL),
               let note = try? Note.decoded(from: backup) {
                return LoadedNote(
                    note: note,
                    banner: "The note was damaged; the last backup was loaded."
                )
            }
            return LoadedNote(
                note: Note(blocks: []),
                readOnly: .corrupt,
                banner: "This note could not be read. It will not be modified."
            )
        }
    }

    // MARK: - Save

    public func save(_ note: Note) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: assetsURL, withIntermediateDirectories: true)

        try writeShrinkBackupIfNeeded(for: note)
        let data = try note.encoded()
        try atomicWrite(data, to: contentURL)
        try garbageCollectAssets(referenced: Set(note.imageHashes))
    }

    private func writeShrinkBackupIfNeeded(for note: Note) throws {
        guard let previousData = try? Data(contentsOf: contentURL),
              let previous = try? Note.decoded(from: previousData) else {
            return
        }
        let before = previous.textLength
        let after = note.textLength
        let shrunkByMoreThan80Percent = Double(after) < Double(before) * 0.2
        guard shrunkByMoreThan80Percent, before - after > 500 else { return }
        try? FileManager.default.removeItem(at: backupURL)
        try FileManager.default.copyItem(at: contentURL, to: backupURL)
    }

    private func atomicWrite(_ data: Data, to destination: URL) throws {
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(destination.lastPathComponent + ".tmp")
        try? FileManager.default.removeItem(at: temporary)
        try data.write(to: temporary)

        let handle = try FileHandle(forWritingTo: temporary)
        try handle.synchronize()
        try handle.close()

        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: destination)
        }
    }

    private func garbageCollectAssets(referenced: Set<String>) throws {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: assetsURL.path)) ?? []
        for name in names {
            let hash = (name as NSString).deletingPathExtension
            if !referenced.contains(hash) {
                try? FileManager.default.removeItem(at: assetsURL.appendingPathComponent(name))
            }
        }
    }

    // MARK: - Assets

    @discardableResult
    public func writeAsset(_ data: Data) throws -> String {
        try FileManager.default.createDirectory(at: assetsURL, withIntermediateDirectories: true)
        let hash = Assets.hash(of: data)
        let destination = assetURL(for: hash)
        if !FileManager.default.fileExists(atPath: destination.path) {
            try atomicWrite(data, to: destination)
        }
        return hash
    }

    public func assetData(hash: String) throws -> Data {
        let url = assetURL(for: hash)
        guard let data = try? Data(contentsOf: url) else {
            throw NotePackageError.assetMissing(hash)
        }
        return data
    }
}
```

- [ ] **Step 4: Add the best-effort decoder used for newer versions**

Append to `Sources/NoteCore/Note.swift`:

```swift
public extension Note {
    /// Decodes blocks while ignoring the version field, used only to display a
    /// note written by a newer Blot. The result is never written back.
    static func decodedIgnoringVersion(from data: Data) throws -> Note {
        try decoded(from: data.replacingVersionField())
    }
}

private extension Data {
    func replacingVersionField() -> Data {
        guard var object = try? JSONSerialization.jsonObject(with: self) as? [String: Any] else {
            return self
        }
        object["version"] = Note.currentVersion
        return (try? JSONSerialization.data(withJSONObject: object)) ?? self
    }
}
```

- [ ] **Step 5: Run tests to verify they pass**

Run: `./test.sh --filter NotePackageTests`
Expected: PASS, 14 tests.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat(NoteCore): package load, atomic save, shrink guard, asset GC"
```

---

### Task 5: Word index and suggestions

**Files:**
- Create: `Sources/NoteCore/WordIndex.swift`
- Create: `Tests/NoteCoreTests/WordIndexTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `public struct WordIndex: Sendable { public init(); public mutating func rebuild(from text: String); public func suggestions(for prefix: String, limit: Int) -> [String]; public var wordCount: Int }`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import NoteCore

final class WordIndexTests {
    @Test func SuggestsWordsPresentInDocument() {
        var index = WordIndex()
        index.rebuild(from: "the mango is sweet. mango mango.\nbanana")
        #expect(index.suggestions(for: "man", limit: 8) == ["mango"])
    }

    @Test func IgnoresWordsShorterThanTwoCharacters() {
        var index = WordIndex()
        index.rebuild(from: "a b c ab")
        #expect(index.suggestions(for: "a", limit: 8) == ["ab"])
    }

    @Test func RanksByFrequencyThenAlphabetically() {
        var index = WordIndex()
        index.rebuild(from: "apple apricot apple banana")
        #expect(index.suggestions(for: "ap", limit: 8) == ["apple", "apricot"])
        #expect(index.suggestions(for: "ban", limit: 8) == ["banana"])
    }

    @Test func SuggestionIsCaseInsensitiveButPreservesMostCommonCasing() {
        var index = WordIndex()
        index.rebuild(from: "Mango mango Mango MANGO")
        #expect(index.suggestions(for: "man", limit: 8) == ["Mango"])
    }

    @Test func PrefixMustMatchFromTheStart() {
        var index = WordIndex()
        index.rebuild(from: "mango tango")
        #expect(index.suggestions(for: "ango", limit: 8) == [])
    }

    @Test func LimitIsRespected() {
        var index = WordIndex()
        index.rebuild(from: "aa ab ac ad ae af ag ah")
        #expect(index.suggestions(for: "a", limit: 3).count == 3)
    }

    @Test func VietnameseAndEmojiAreTreatedSensibly() {
        var index = WordIndex()
        index.rebuild(from: "Tiếng Việt rất đẹp 👋 ngon quá")
        #expect(index.suggestions(for: "tiế", limit: 8) == ["Tiếng"])
        #expect(index.suggestions(for: "việ", limit: 8) == ["Việt"])
    }

    @Test func RebuildReplacesPreviousContent() {
        var index = WordIndex()
        index.rebuild(from: "alpha")
        index.rebuild(from: "beta")
        #expect(index.suggestions(for: "al", limit: 8) == [])
        #expect(index.suggestions(for: "be", limit: 8) == ["beta"])
    }

    @Test func UnderscoreAndDigitsCountAsWordCharacters() {
        var index = WordIndex()
        index.rebuild(from: "note_id v2 42abc")
        #expect(index.suggestions(for: "note_", limit: 8) == ["note_id"])
        #expect(index.suggestions(for: "42", limit: 8) == ["42abc"])
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter WordIndexTests`
Expected: FAIL — `cannot find 'WordIndex' in scope`.

- [ ] **Step 3: Write `Sources/NoteCore/WordIndex.swift`**

```swift
import Foundation

public struct WordIndex: Sendable {
    private struct Entry {
        var count: Int
        var casing: [String: Int]
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    public var wordCount: Int { entries.count }

    public mutating func rebuild(from text: String) {
        var fresh: [String: Entry] = [:]
        for word in WordIndex.words(in: text) {
            let key = word.lowercased()
            var entry = fresh[key] ?? Entry(count: 0, casing: [:])
            entry.count += 1
            entry.casing[word, default: 0] += 1
            fresh[key] = entry
        }
        entries = fresh
    }

    public func suggestions(for prefix: String, limit: Int) -> [String] {
        let needle = prefix.lowercased()
        guard !needle.isEmpty, limit > 0 else { return [] }

        var matches: [(key: String, count: Int, casing: String)] = []
        for (key, entry) in entries where key.hasPrefix(needle) && key != needle {
            let best = entry.casing.max { left, right in
                if left.value != right.value { return left.value < right.value }
                return left.key > right.key
            }
            matches.append((key, entry.count, best?.key ?? key))
        }

        matches.sort { left, right in
            if left.count != right.count { return left.count > right.count }
            return left.key < right.key
        }

        return matches.prefix(limit).map(\.casing)
    }

    static func words(in text: String) -> [String] {
        var result: [String] = []
        var current = String.UnicodeScalarView()

        func flush() {
            guard current.count >= 2 else {
                current.removeAll()
                return
            }
            result.append(String(current))
            current.removeAll()
        }

        for scalar in text.unicodeScalars {
            let isWord = CharacterSet.alphanumerics.contains(scalar) || scalar == "_"
            if isWord {
                current.append(scalar)
            } else {
                flush()
            }
        }
        flush()
        return result
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./test.sh --filter WordIndexTests`
Expected: PASS, 9 tests.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat(NoteCore): word index and prefix suggestions"
```

---

### Task 6: Indentation transforms

**Files:**
- Create: `Sources/NoteCore/Indenting.swift`
- Create: `Tests/NoteCoreTests/IndentingTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `public struct TextEdit: Equatable { public var text: String; public var selection: NSRange; public init(text:selection:) }`
  - `public enum Indenting { public static let tabWidth: Int; public static func indent(_ text: String, selection: NSRange) -> TextEdit; public static func outdent(_ text: String, selection: NSRange) -> TextEdit }`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import NoteCore

final class IndentingTests {
    @Test func IndentSingleLineAtCaret() {
        let result = Indenting.indent("hello", selection: NSRange(location: 2, length: 0))
        #expect(result.text == "\thello")
        #expect(result.selection == NSRange(location: 3, length: 0))
    }

    @Test func IndentMultipleSelectedLines() {
        let text = "one\ntwo\nthree"
        let result = Indenting.indent(text, selection: NSRange(location: 1, length: 7))
        #expect(result.text == "\tone\n\ttwo\nthree")
        // Original range [1, 8) maps to [2, 10) after two tabs are inserted.
        #expect(result.selection == NSRange(location: 2, length: 8))
    }

    @Test func IndentDoesNotAffectLineAfterSelectionEndsAtLineStart() {
        let text = "one\ntwo"
        let result = Indenting.indent(text, selection: NSRange(location: 0, length: 4))
        #expect(result.text == "\tone\ntwo")
    }

    @Test func OutdentRemovesLeadingTab() {
        let result = Indenting.outdent("\thello", selection: NSRange(location: 2, length: 0))
        #expect(result.text == "hello")
        #expect(result.selection == NSRange(location: 1, length: 0))
    }

    @Test func OutdentRemovesUpToFourLeadingSpaces() {
        let result = Indenting.outdent("    hello", selection: NSRange(location: 6, length: 0))
        #expect(result.text == "hello")
        #expect(result.selection == NSRange(location: 2, length: 0))
    }

    @Test func OutdentOnUnindentedLineIsNoOp() {
        let input = "hello"
        let result = Indenting.outdent(input, selection: NSRange(location: 2, length: 0))
        #expect(result.text == input)
        #expect(result.selection == NSRange(location: 2, length: 0))
    }

    @Test func OutdentMultipleLines() {
        let text = "\ta\n\tb\nc"
        let result = Indenting.outdent(text, selection: NSRange(location: 0, length: 6))
        #expect(result.text == "a\nb\nc")
    }

    @Test func IndentEmptyText() {
        let result = Indenting.indent("", selection: NSRange(location: 0, length: 0))
        #expect(result.text == "\t")
        #expect(result.selection == NSRange(location: 1, length: 0))
    }

    @Test func OutdentKeepsNonSpaceIndentationIntact() {
        // A line starting with a tab followed by spaces loses only the tab.
        let result = Indenting.outdent("\t  x", selection: NSRange(location: 3, length: 0))
        #expect(result.text == "  x")
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter IndentingTests`
Expected: FAIL — `cannot find 'Indenting' in scope`.

- [ ] **Step 3: Write `Sources/NoteCore/Indenting.swift`**

```swift
import Foundation

public struct TextEdit: Equatable {
    public var text: String
    public var selection: NSRange

    public init(text: String, selection: NSRange) {
        self.text = text
        self.selection = selection
    }
}

public enum Indenting {
    public static let tabWidth = 4

    public static func indent(_ text: String, selection: NSRange) -> TextEdit {
        let lines = LineRange.lineStarts(in: text, selection: selection)
        guard !lines.isEmpty else {
            return TextEdit(text: text, selection: selection)
        }

        let mutable = NSMutableString(string: text)
        var inserted = 0
        for line in lines {
            let location = line.lowerBound + inserted
            mutable.insert("\t", at: location)
            inserted += 1
        }

        let newText = mutable as String
        let selectionStart = selection.location + countLines(startingAtOrBefore: lines, location: selection.location)
        let selectionEnd = selection.location + selection.length + inserted
        return TextEdit(
            text: newText,
            selection: NSRange(location: selectionStart, length: max(0, selectionEnd - selectionStart))
        )
    }

    public static func outdent(_ text: String, selection: NSRange) -> TextEdit {
        let lines = LineRange.lineStarts(in: text, selection: selection)
        guard !lines.isEmpty else {
            return TextEdit(text: text, selection: selection)
        }

        let mutable = NSMutableString(string: text)
        var removedBeforeSelectionStart = 0
        var removedTotal = 0

        for line in lines {
            let adjusted = line.lowerBound - removedTotal
            guard adjusted < mutable.length else { continue }

            if mutable.character(at: adjusted) == 0x09 {
                mutable.deleteCharacters(in: NSRange(location: adjusted, length: 1))
                removedTotal += 1
                if line.lowerBound < selection.location {
                    removedBeforeSelectionStart += 1
                }
            } else {
                var spaces = 0
                while spaces < tabWidth,
                      adjusted + spaces < mutable.length,
                      mutable.character(at: adjusted + spaces) == 0x20 {
                    spaces += 1
                }
                if spaces > 0 {
                    mutable.deleteCharacters(in: NSRange(location: adjusted, length: spaces))
                    removedTotal += spaces
                    let affected = min(spaces, max(0, selection.location - line.lowerBound))
                    removedBeforeSelectionStart += affected
                }
            }
        }

        let newText = mutable as String
        let newStart = max(0, selection.location - removedBeforeSelectionStart)
        let newLength = max(0, (selection.location + selection.length - removedBeforeSelectionStart) - newStart)
        return TextEdit(text: newText, selection: NSRange(location: newStart, length: newLength))
    }

    private static func countLines(startingAtOrBefore lines: [Int], location: Int) -> Int {
        lines.filter { $0 <= location }.count
    }
}

enum LineRange {
    /// Absolute character offsets of every line start touched by the selection.
    /// A selection ending exactly at a line start does not include that line.
    static func lineStarts(in text: String, selection: NSRange) -> [Int] {
        let ns = text as NSString
        let length = ns.length

        if length == 0 {
            return [0]
        }

        let start = min(max(0, selection.location), length)
        let end = min(max(0, selection.location + selection.length), length)
        let effectiveEnd = (selection.length > 0 && end > start) ? end - 1 : start

        var starts: [Int] = []
        var index = 0
        while index <= effectiveEnd {
            if index == 0 || ns.character(at: index - 1) == 0x0A {
                starts.append(index)
            }
            index += 1
        }
        if starts.isEmpty { starts = [start] }
        return starts
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./test.sh --filter IndentingTests`
Expected: PASS, 9 tests.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat(NoteCore): indent and outdent transforms"
```

---

### Task 7: Deletion via the system Trash

**Files:**
- Create: `Sources/NoteCore/Deletion.swift`
- Create: `Tests/NoteCoreTests/DeletionTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `public protocol TrashMoving { func moveToTrash(_ url: URL) throws -> URL }`
  - `public struct SystemTrash: TrashMoving { public init() }`
  - `public enum Deletion { @discardableResult public static func delete(contentsOf url: URL, using mover: TrashMoving) throws -> URL }`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import NoteCore

private struct FakeTrash: TrashMoving {
    let destination: URL
    func moveToTrash(_ url: URL) throws -> URL {
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

private struct FailingTrash: TrashMoving {
    struct Failure: Error {}
    func moveToTrash(_ url: URL) throws -> URL { throw Failure() }
}

final class DeletionTests {
    private var root: URL!

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("blot-delete-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func DeleteMovesPackageWithoutCopying() throws {
        let package = try NotePackage.create(at: root.appendingPathComponent("Note.note"))
        try package.save(Note(blocks: [.text("hello")]))

        let trash = root.appendingPathComponent("trashed/Note.note")
        try FileManager.default.createDirectory(
            at: trash.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let result = try Deletion.delete(contentsOf: package.url, using: FakeTrash(destination: trash))
        #expect(result == trash)
        #expect(!(FileManager.default.fileExists(atPath: package.url.path)))
        #expect(FileManager.default.fileExists(atPath: trash.path))
    }

    @Test func FailedDeleteLeavesPackageInPlace() throws {
        let package = try NotePackage.create(at: root.appendingPathComponent("Note.note"))
        try package.save(Note(blocks: [.text("hello")]))

        #expect(throws: FailingTrash.Failure.self) {
            try Deletion.delete(contentsOf: package.url, using: FailingTrash())
        }
        #expect(FileManager.default.fileExists(atPath: package.url.path))
        #expect(try package.load().note.blocks == [.text("hello")])
    }

    @Test func SystemTrashReportsResultingURL() throws {
        let file = root.appendingPathComponent("throwaway-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: file)
        let moved = try SystemTrash().moveToTrash(file)
        #expect(!(FileManager.default.fileExists(atPath: file.path)))
        #expect(moved.path.contains(".Trash"))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter DeletionTests`
Expected: FAIL — `cannot find 'Deletion' in scope`.

- [ ] **Step 3: Write `Sources/NoteCore/Deletion.swift`**

```swift
import Foundation

public protocol TrashMoving {
    func moveToTrash(_ url: URL) throws -> URL
}

public struct SystemTrash: TrashMoving {
    public init() {}

    public func moveToTrash(_ url: URL) throws -> URL {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        return (resulting as URL?) ?? url
    }
}

public enum Deletion {
    /// Moves `url` to the system Trash. On failure the original stays exactly
    /// where it was and the error is propagated; there is no fallback delete.
    @discardableResult
    public static func delete(contentsOf url: URL, using mover: TrashMoving = SystemTrash()) throws -> URL {
        try mover.moveToTrash(url)
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./test.sh --filter DeletionTests`
Expected: PASS, 3 tests. `testSystemTrashReportsResultingURL` puts one throwaway file in your Trash; that is the price of testing the real mover.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat(NoteCore): delete via system Trash with failure safety"
```

---

### Task 8: Blocks ⇄ attributed string conversion

**Files:**
- Create: `Sources/BlotKit/BlockConversion.swift`
- Create: `Tests/BlotKitTests/BlockConversionTests.swift`

**Interfaces:**
- Consumes: `Note`, `Block` from NoteCore.
- Produces:
  - `public let attachmentCharacter: unichar` (0xFFFC)
  - `public final class BlotAttachment: NSTextAttachment { public let assetHash: String; public var width: Double?; public init(hash:width:) }`
  - `public enum BlockConversion { public static func attributedString(from note: Note, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString; public static func note(from storage: NSAttributedString) -> Note }`

- [ ] **Step 1: Write the failing tests**

```swift
import AppKit
import Testing
import NoteCore
@testable import BlotKit

final class BlockConversionTests {
    private let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular),
    ]

    @Test func TextOnlyRoundTrip() {
        let note = Note(blocks: [.text("hello\n\tworld")])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(BlockConversion.note(from: string) == note)
    }

    @Test func ImageBecomesOneAttachmentCharacter() {
        let note = Note(blocks: [.text("a"), .image(hash: "h1", width: nil), .text("b")])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(string.length == 3)
        #expect((string.string as NSString).character(at: 1) == attachmentCharacter)
    }

    @Test func ImageRoundTripPreservesHashAndWidth() {
        let note = Note(blocks: [.text("x"), .image(hash: "abc", width: 640)])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(BlockConversion.note(from: string) == note)
    }

    @Test func ConsecutiveImagesRoundTrip() {
        let note = Note(blocks: [
            .image(hash: "a", width: nil),
            .image(hash: "b", width: 100),
        ])
        let string = BlockConversion.attributedString(from: note, attributes: attrs)
        #expect(BlockConversion.note(from: string) == note)
    }

    @Test func EmptyNoteRoundTripsAsNoBlocks() {
        #expect(BlockConversion.note(from: NSAttributedString(string: "")) == Note(blocks: []))
    }

    @Test func PlainAttachmentCharacterWithoutAttachmentIsTreatedAsText() {
        let plain = NSAttributedString(string: "a\u{FFFC}b", attributes: attrs)
        #expect(BlockConversion.note(from: plain) == Note(blocks: [.text("a\u{FFFC}b")]))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter BlockConversionTests`
Expected: FAIL — `cannot find 'BlockConversion' in scope`.

- [ ] **Step 3: Write `Sources/BlotKit/BlockConversion.swift`**

```swift
import AppKit
import NoteCore

public let attachmentCharacter: unichar = 0xFFFC

public final class BlotAttachment: NSTextAttachment {
    public let hash: String
    public var width: Double?
    /// Supplies the text container width so the cell can fit images to it.
    public weak var sizeSource: ImageSizing?

    public init(hash: String, width: Double?) {
        self.hash = hash
        self.width = width
        super.init(data: nil, ofType: nil)
        self.fileWrapper = nil
    }

    required init?(coder: NSCoder) { nil }
}

@MainActor
public protocol ImageSizing: AnyObject {
    var availableWidth: CGFloat { get }
}

public enum BlockConversion {
    public static func attributedString(
        from note: Note,
        attributes: [NSAttributedString.Key: Any]
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for block in note.blocks {
            switch block {
            case .text(let value):
                result.append(NSAttributedString(string: value, attributes: attributes))
            case .image(let hash, let width):
                let attachment = BlotAttachment(hash: hash, width: width)
                let character = NSMutableAttributedString(attachment: attachment)
                result.append(character)
            }
        }
        return result
    }

    public static func note(from storage: NSAttributedString) -> Note {
        var blocks: [Block] = []
        var pending = ""

        let string = storage.string as NSString
        storage.enumerateAttribute(
            .attachment,
            in: NSRange(location: 0, length: storage.length)
        ) { value, range, _ in
            if let attachment = value as? BlotAttachment {
                if !pending.isEmpty {
                    blocks.append(.text(pending))
                    pending = ""
                }
                blocks.append(.image(hash: attachment.assetHash, width: attachment.width))
            } else {
                pending += string.substring(with: range)
            }
        }

        if !pending.isEmpty {
            blocks.append(.text(pending))
        }
        return Note(blocks: blocks)
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./test.sh --filter BlockConversionTests`
Expected: PASS, 6 tests.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat(BlotKit): note blocks to attributed string conversion"
```

---

### Task 9: EditorTextView — configuration, paste, indentation

**Files:**
- Create: `Sources/BlotKit/EditorTextView.swift`
- Create: `Sources/BlotKit/ImagePaste.swift`
- Create: `Tests/BlotKitTests/EditorTextViewTests.swift`

**Interfaces:**
- Consumes: `Indenting`, `TextEdit`, `Note` from NoteCore; `BlotAttachment` from task 8.
- Produces:
  - `public protocol EditorTextViewDelegate: AnyObject` with `editorTextDidChange(_:)`, `editor(_:storeImage:) -> String?`, `editor(_:thumbnailFor:) -> NSImage?`, `editor(_:fullImageFor:) -> NSImage?`, `editor(_:requestZoom:)`
  - `public final class EditorTextView: NSTextView` with `editorDelegate`, `pasteboard`, `isReadOnly`, `fontSize`, `monospaced`, `insertImageAttachment(hash:width:)`, `setNote(_:)`, `noteContents()`, `applyTheme(fontSize:monospaced:)`, `@objc indentSelection(_:)`, `@objc outdentSelection(_:)`
  - `public enum ImagePaste { public static func imageData(from: NSPasteboard) -> Data? }`

- [ ] **Step 1: Write the failing tests**

```swift
import AppKit
import NoteCore
import Testing
@testable import BlotKit

private final class FakeEditorDelegate: EditorTextViewDelegate {
    var storedImage: Data?
    var hashToReturn: String? = "hash1"
    var changeCount = 0
    var zoomRequest: String?

    func editorTextDidChange(_ editor: EditorTextView) { changeCount += 1 }
    func editor(_ editor: EditorTextView, storeImage data: Data) -> String? {
        storedImage = data
        return hashToReturn
    }
    func editor(_ editor: EditorTextView, thumbnailFor hash: String) -> NSImage? { nil }
    func editor(_ editor: EditorTextView, fullImageFor hash: String) -> NSImage? { nil }
    func editor(_ editor: EditorTextView, requestZoom hash: String) { zoomRequest = hash }
}

final class EditorTextViewTests {
    private func makeEditor() -> EditorTextView {
        let editor = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        editor.textContainer?.containerSize = NSSize(width: 584, height: 4000)
        editor.string = ""
        return editor
    }

    private func scratchPasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("blot-test-\(UUID().uuidString)"))
        pasteboard.clearContents()
        return pasteboard
    }

    private func pngData() -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        return rep.representation(using: .png, properties: [:])!
    }

    @Test func PasteInsertsPlainTextAndDropsRichFormatting() {
        let editor = makeEditor()
        let pasteboard = scratchPasteboard()
        let rich = NSAttributedString(
            string: "bold",
            attributes: [.font: NSFont.boldSystemFont(ofSize: 42)]
        )
        let rtf = try! rich.data(
            from: NSRange(location: 0, length: rich.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        pasteboard.declareTypes([.rtf, .string], owner: nil)
        pasteboard.setData(rtf, forType: .rtf)
        pasteboard.setString("bold", forType: .string)
        editor.pasteboard = pasteboard

        editor.paste(nil)

        #expect(editor.string == "bold")
        let font = editor.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        #expect(font?.pointSize == Theme.editorFontSize)
    }

    @Test func PasteOfImageStoresAssetAndInsertsAttachment() {
        let editor = makeEditor()
        let fake = FakeEditorDelegate()
        editor.editorDelegate = fake
        let pasteboard = scratchPasteboard()
        let data = pngData()
        pasteboard.declareTypes([.png], owner: nil)
        pasteboard.setData(data, forType: .png)
        editor.pasteboard = pasteboard

        editor.paste(nil)

        #expect(fake.storedImage == data)
        #expect(editor.string == "\u{FFFC}\n")
        #expect(editor.noteContents().imageHashes == ["hash1"])
    }

    @Test func ImagePasteAddsLeadingBreakWhenCaretFollowsText() {
        let editor = makeEditor()
        let fake = FakeEditorDelegate()
        editor.editorDelegate = fake
        let pasteboard = scratchPasteboard()
        pasteboard.declareTypes([.png], owner: nil)
        pasteboard.setData(pngData(), forType: .png)
        editor.pasteboard = pasteboard
        editor.string = "abc"
        editor.setSelectedRange(NSRange(location: 3, length: 0))

        editor.paste(nil)

        #expect(editor.string == "abc\n\u{FFFC}\n")
        #expect(editor.noteContents().blocks.count == 2)
    }

    @Test func StoreImageFailureInsertsNothing() {
        let editor = makeEditor()
        let fake = FakeEditorDelegate()
        fake.hashToReturn = nil
        editor.editorDelegate = fake
        let pasteboard = scratchPasteboard()
        pasteboard.declareTypes([.png], owner: nil)
        pasteboard.setData(pngData(), forType: .png)
        editor.pasteboard = pasteboard

        editor.paste(nil)

        #expect(editor.string == "")
    }

    @Test func TabInsertsLiteralTab() {
        let editor = makeEditor()
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.insertTab(nil)
        #expect(editor.string == "\t")
    }

    @Test func BacktabOutdentsCurrentLine() {
        let editor = makeEditor()
        editor.string = "\tx"
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        editor.insertBacktab(nil)
        #expect(editor.string == "x")
        #expect(editor.selectedRange() == NSRange(location: 1, length: 0))
    }

    @Test func IndentAndOutdentSelectionActions() {
        let editor = makeEditor()
        editor.string = "a\nb"
        editor.setSelectedRange(NSRange(location: 0, length: 3))
        editor.indentSelection(nil)
        #expect(editor.string == "\ta\n\tb")
        editor.outdentSelection(nil)
        #expect(editor.string == "a\nb")
    }

    @Test func DelegateIsNotifiedOfTextChanges() {
        let editor = makeEditor()
        let fake = FakeEditorDelegate()
        editor.editorDelegate = fake
        editor.insertText("hello", replacementRange: NSRange(location: 0, length: 0))
        #expect(fake.changeCount > 0)
    }

    @Test func ReadOnlyDisablesPasteAndTyping() {
        let editor = makeEditor()
        editor.isReadOnly = true
        editor.pasteboard = scratchPasteboard()
        editor.pasteboard.setString("nope", forType: .string)
        editor.paste(nil)
        #expect(editor.string == "")
        #expect(!(editor.isEditable))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter EditorTextViewTests`
Expected: FAIL — `cannot find 'EditorTextView' in scope`.

- [ ] **Step 3: Write `Sources/BlotKit/ImagePaste.swift`**

```swift
import AppKit

public enum ImagePaste {
    /// Returns PNG or TIFF bytes from the pasteboard, converting to PNG where
    /// possible. Returns nil when the pasteboard holds no image, so callers can
    /// fall through to text paste.
    public static func imageData(from pasteboard: NSPasteboard) -> Data? {
        if let png = pasteboard.data(forType: .png) {
            return png
        }
        if let tiff = pasteboard.data(forType: .tiff) {
            return pngData(from: tiff) ?? tiff
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           let first = urls.first,
           let image = NSImage(contentsOf: first),
           let tiff = image.tiffRepresentation {
            return pngData(from: tiff)
        }
        if let rtfd = pasteboard.data(forType: .rtfd),
           let wrapper = try? FileWrapper(serializedRepresentation: rtfd) {
            for child in wrapper.fileWrappers?.values ?? [] {
                if let data = child.regularFileContents, NSImage(data: data) != nil {
                    return data
                }
            }
        }
        return nil
    }

    private static func pngData(from tiff: Data) -> Data? {
        guard let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
```

- [ ] **Step 4: Write `Sources/BlotKit/EditorTextView.swift`**

```swift
import AppKit
import NoteCore

public protocol EditorTextViewDelegate: AnyObject {
    func editorTextDidChange(_ editor: EditorTextView)
    func editor(_ editor: EditorTextView, storeImage data: Data) -> String?
    func editor(_ editor: EditorTextView, thumbnailFor hash: String) -> NSImage?
    func editor(_ editor: EditorTextView, fullImageFor hash: String) -> NSImage?
    func editor(_ editor: EditorTextView, requestZoom hash: String)
}

public final class EditorTextView: NSTextView {
    public weak var editorDelegate: EditorTextViewDelegate?
    public var pasteboard: NSPasteboard = .general
    public var fontSize: CGFloat = Theme.editorFontSize
    public var monospaced: Bool = true

    public var isReadOnly: Bool = false {
        didSet { isEditable = !isReadOnly }
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    public required init?(coder: NSCoder) { nil }

    // MARK: - Setup

    private func configure() {
        isRichText = true
        importsGraphics = true
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        allowsUndo = true

        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isSmartInsertDeleteEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false

        isHorizontallyResizable = false
        isVerticallyResizable = true
        autoresizingMask = [.width]
        textContainerInset = NSSize(width: Theme.textInset, height: Theme.textInset)
        textContainer?.widthTracksTextView = true
        textContainer?.containerSize = NSSize(
            width: 0,
            height: CGFloat.greatestFiniteMagnitude
        )
        backgroundColor = Theme.backgroundColor()
        insertionPointColor = .textColor
        applyTheme(fontSize: fontSize, monospaced: monospaced)
    }

    public func applyTheme(fontSize: CGFloat, monospaced: Bool) {
        self.fontSize = fontSize
        self.monospaced = monospaced
        let attributes = baseAttributes
        font = attributes[.font] as? NSFont
        typingAttributes = attributes
        if let storage = textStorage, storage.length > 0 {
            storage.addAttributes(attributes, range: NSRange(location: 0, length: storage.length))
            storage.addAttribute(
                .paragraphStyle,
                value: attributes[.paragraphStyle] as Any,
                range: NSRange(location: 0, length: storage.length)
            )
        }
        backgroundColor = Theme.backgroundColor()
    }

    public var baseAttributes: [NSAttributedString.Key: Any] {
        let font = Theme.editorFont(size: fontSize, monospaced: monospaced)
        let style = NSMutableParagraphStyle()
        style.defaultTabInterval = ("    " as NSString).size(withAttributes: [.font: font]).width
        style.tabStops = []
        style.lineHeightMultiple = 1.2
        return [
            .font: font,
            .foregroundColor: Theme.textColor(),
            .paragraphStyle: style,
        ]
    }

    var fullRange: NSRange {
        NSRange(location: 0, length: textStorage?.length ?? 0)
    }

    // MARK: - Note conversion

    public func setNote(_ note: Note) {
        guard let storage = textStorage else { return }
        let attributed = NSMutableAttributedString(
            attributedString: BlockConversion.attributedString(from: note, attributes: baseAttributes)
        )
        attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: attributed.length)) { value, _, _ in
            if let attachment = value as? BlotAttachment {
                attachment.sizeSource = self
            }
        }
        storage.setAttributedString(attributed)
        setSelectedRange(NSRange(location: 0, length: 0))
    }

    public func noteContents() -> Note {
        BlockConversion.note(from: textStorage ?? NSAttributedString())
    }

    // MARK: - Indentation

    public override func insertTab(_ sender: Any?) {
        guard !isReadOnly else { return }
        insertText("\t", replacementRange: selectedRange())
    }

    public override func insertBacktab(_ sender: Any?) {
        outdentSelection(sender)
    }

    @objc public func indentSelection(_ sender: Any?) {
        guard !isReadOnly, let storage = textStorage else { return }
        apply(Indenting.indent(storage.string, selection: selectedRange()))
    }

    @objc public func outdentSelection(_ sender: Any?) {
        guard !isReadOnly, let storage = textStorage else { return }
        apply(Indenting.outdent(storage.string, selection: selectedRange()))
    }

    private func apply(_ edit: TextEdit) {
        guard let storage = textStorage else { return }
        let whole = NSRange(location: 0, length: storage.length)
        guard shouldChangeText(in: whole, replacementString: edit.text) else { return }
        storage.replaceCharacters(in: whole, with: edit.text)
        storage.addAttributes(baseAttributes, range: NSRange(location: 0, length: storage.length))
        didChangeText()
        setSelectedRange(edit.selection)
    }

    // MARK: - Paste

    public override func paste(_ sender: Any?) {
        guard !isReadOnly else { return }

        if let data = ImagePaste.imageData(from: pasteboard),
           let hash = editorDelegate?.editor(self, storeImage: data) {
            insertImageAttachment(hash: hash, width: nil)
            return
        }

        if let text = pasteboard.string(forType: .string) {
            insertText(text, replacementRange: selectedRange())
            return
        }

        super.paste(sender)
    }

    public func insertImageAttachment(hash: String, width: Double?) {
        guard !isReadOnly, let storage = textStorage else { return }
        let attachment = BlotAttachment(hash: hash, width: width)
        attachment.sizeSource = self

        let insertion = NSMutableAttributedString()
        let caret = selectedRange()
        let ns = storage.string as NSString
        if caret.location > 0, ns.character(at: caret.location - 1) != 0x0A {
            insertion.append(NSAttributedString(string: "\n", attributes: baseAttributes))
        }
        insertion.append(NSAttributedString(attachment: attachment))
        insertion.append(NSAttributedString(string: "\n", attributes: baseAttributes))

        guard shouldChangeText(in: caret, replacementString: insertion.string) else { return }
        storage.replaceCharacters(in: caret, with: insertion)
        didChangeText()
        setSelectedRange(NSRange(location: caret.location + insertion.length, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    // MARK: - Change notification

    public override func didChangeText() {
        super.didChangeText()
        editorDelegate?.editorTextDidChange(self)
    }
}

extension EditorTextView: ImageSizing {
    public var availableWidth: CGFloat {
        let containerWidth = textContainer?.containerSize.width ?? bounds.width
        return max(40, containerWidth - textContainerInset.width * 2)
    }
}
```

- [ ] **Step 5: Run tests to verify they pass**

Run: `./test.sh --filter EditorTextViewTests`
Expected: PASS, 9 tests.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat(BlotKit): editor text view with plain paste, image paste, indentation"
```

---

### Task 10: Image display — cells, thumbnail cache, overlay viewer

**Files:**
- Create: `Sources/BlotKit/ImageCache.swift`
- Create: `Sources/BlotKit/ImageAttachmentCell.swift`
- Create: `Sources/BlotKit/ImageOverlay.swift`
- Modify: `Sources/BlotKit/BlockConversion.swift` (add `imageProvider` to `BlotAttachment`)
- Modify: `Sources/BlotKit/EditorTextView.swift` (wire providers, double-click zoom, resize keys)
- Create: `Tests/BlotKitTests/ImageCacheTests.swift`

**Interfaces:**
- Consumes: `BlotAttachment`, `EditorTextView`, `EditorTextViewDelegate`, `NotePackage`.
- Produces:
  - `public protocol ImageProviding: AnyObject { func thumbnail(for hash: String) -> NSImage?; func fullImage(for hash: String) -> NSImage? }`
  - `public final class ImageCache { public init(packageURL: URL); public func thumbnail(hash:) -> NSImage?; public func fullImage(hash:) -> NSImage? }`
  - `public final class ImageAttachmentCell: NSTextAttachmentCell { public init(attachment: BlotAttachment) }`
  - `public final class ImageOverlayView: NSView { public static func present(image: NSImage, in window: NSWindow); public func dismiss() }`
  - `EditorTextView.noteContents()`, `EditorTextView.setNote(_:)` also wire `imageProvider`.

- [ ] **Step 1: Write the failing test**

```swift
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
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter ImageCacheTests`
Expected: FAIL — `cannot find 'ImageCache' in scope`.

- [ ] **Step 3: Write `Sources/BlotKit/ImageCache.swift`**

```swift
import AppKit
import ImageIO
import NoteCore

public final class ImageCache {
    private let packageURL: URL
    private var thumbnails: [String: NSImage] = [:]
    private var order: [String] = []
    private let limit = 40
    public static let thumbnailPixelLimit: CGFloat = 1600

    public init(packageURL: URL) {
        self.packageURL = packageURL
    }

    private func assetURL(hash: String) -> URL {
        packageURL.appendingPathComponent("assets").appendingPathComponent(Assets.fileName(for: hash))
    }

    public func thumbnail(hash: String) -> NSImage? {
        if let cached = thumbnails[hash] { return cached }
        guard let data = try? Data(contentsOf: assetURL(hash: hash)),
              let image = ImageCache.downsampled(data, maxPixel: ImageCache.thumbnailPixelLimit)
        else { return nil }
        thumbnails[hash] = image
        order.append(hash)
        if order.count > limit {
            let evicted = order.removeFirst()
            thumbnails[evicted] = nil
        }
        return image
    }

    public func fullImage(hash: String) -> NSImage? {
        guard let data = try? Data(contentsOf: assetURL(hash: hash)) else { return nil }
        return NSImage(data: data)
    }

    static func downsampled(_ data: Data, maxPixel: CGFloat) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixel),
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}
```

- [ ] **Step 4: Write `Sources/BlotKit/ImageAttachmentCell.swift`**

```swift
import AppKit

public protocol ImageProviding: AnyObject {
    func thumbnail(for hash: String) -> NSImage?
    func fullImage(for hash: String) -> NSImage?
}

public final class ImageAttachmentCell: NSTextAttachmentCell {
    private weak var blotAttachment: BlotAttachment?

    public init(attachment: BlotAttachment) {
        self.blotAttachment = attachment
        super.init(imageCell: nil)
    }

    public required init?(coder: NSCoder) { nil }

    private var placeholderSize: NSSize { NSSize(width: 160, height: 90) }

    private func displaySize() -> NSSize {
        guard let attachment = blotAttachment else { return placeholderSize }
        guard let image = attachment.imageProvider?.thumbnail(for: attachment.assetHash),
              image.size.width > 0, image.size.height > 0 else {
            return placeholderSize
        }
        let available = max(40, attachment.sizeSource?.availableWidth ?? image.size.width)
        let requested = attachment.width.map { CGFloat($0) } ?? image.size.width
        let width = min(max(40, requested), available)
        return NSSize(width: width, height: width * image.size.height / image.size.width)
    }

    public override func cellSize() -> NSSize {
        displaySize()
    }

    public override func cellFrame(
        for textContainer: NSTextContainer,
        proposedLineFragment lineFrag: NSRect,
        glyphPosition position: NSPoint,
        characterIndex charIndex: Int
    ) -> NSRect {
        let size = displaySize()
        return NSRect(x: 0, y: 0, width: size.width, height: size.height)
    }

    public override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        guard let attachment = blotAttachment,
              let image = attachment.imageProvider?.thumbnail(for: attachment.assetHash) else {
            NSColor.quaternaryLabelColor.setFill()
            cellFrame.fill()
            return
        }
        image.draw(
            in: cellFrame,
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
    }
}
```

- [ ] **Step 5: Add `imageProvider` to `BlotAttachment`**

In `Sources/BlotKit/BlockConversion.swift`, add to `BlotAttachment`:

```swift
    public weak var imageProvider: ImageProviding?
```

- [ ] **Step 6: Wire attachments and interaction in `EditorTextView`**

Add to the class:

```swift
    private func wire(_ storage: NSAttributedString) {
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            guard let attachment = value as? BlotAttachment else { return }
            attachment.sizeSource = self
            attachment.imageProvider = self
            if attachment.cell == nil {
                attachment.cell = ImageAttachmentCell(attachment: attachment)
            }
        }
    }

    private func attachment(at index: Int) -> BlotAttachment? {
        guard let storage = textStorage, index >= 0, index < storage.length else { return nil }
        return storage.attribute(.attachment, at: index, effectiveRange: nil) as? BlotAttachment
    }

    private func attachmentAtCaret() -> (BlotAttachment, NSRange)? {
        guard let storage = textStorage else { return nil }
        let caret = selectedRange()
        let candidates = [caret.location, max(0, caret.location - 1)]
        for candidate in candidates {
            guard candidate < storage.length else { continue }
            var range = NSRange()
            if let attachment = storage.attribute(.attachment, at: candidate, effectiveRange: &range) as? BlotAttachment {
                return (attachment, range)
            }
        }
        return nil
    }

    public func resizeImageInPlace(factor: CGFloat) {
        guard let (attachment, range) = attachmentAtCaret() else { return }
        let current = attachment.width ?? Double(ImageAttachmentCell(attachment: attachment).cellSize().width)
        attachment.width = max(40, current * Double(factor))
        relayoutAttachment(range)
    }

    public func fitImageToWidth() {
        guard let (attachment, range) = attachmentAtCaret() else { return }
        attachment.width = nil
        relayoutAttachment(range)
    }

    public func resetImageSize() {
        guard let (attachment, range) = attachmentAtCaret() else { return }
        attachment.width = nil
        relayoutAttachment(range)
    }

    private func relayoutAttachment(_ range: NSRange) {
        textStorage?.edited(.editedAttributes, range: range, changeInLength: 0)
        layoutManager?.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        invalidateDisplay(forCharacterRange: range)
        editorDelegate?.editorTextDidChange(self)
    }

    public override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            let point = convert(event.locationInWindow, from: nil)
            let containerPoint = NSPoint(
                x: point.x - textContainerInset.width,
                y: point.y - textContainerInset.height
            )
            let index = characterIndexForInsertion(at: containerPoint)
            if let attachment = attachment(at: index) {
                editorDelegate?.editor(self, requestZoom: attachment.assetHash)
                return
            }
        }
        super.mouseDown(with: event)
    }

    public override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains([.option, .command]) {
            switch event.specialKey {
            case .some(.downArrow):
                resizeImageInPlace(factor: 1.1)
                return
            case .some(.upArrow):
                resizeImageInPlace(factor: 0.9)
                return
            default:
                break
            }
        }
        super.keyDown(with: event)
    }
```

Then change `setNote` and `insertImageAttachment` to call `wire(...)`:
in `setNote`, after `storage.setAttributedString(attributed)` add `wire(storage)`;
in `insertImageAttachment`, after `didChangeText()` add `wire(storage)`.

Finally add the conformance:

```swift
extension EditorTextView: ImageProviding {
    public func thumbnail(for hash: String) -> NSImage? {
        editorDelegate?.editor(self, thumbnailFor: hash)
    }

    public func fullImage(for hash: String) -> NSImage? {
        editorDelegate?.editor(self, fullImageFor: hash)
    }
}
```

- [ ] **Step 7: Write `Sources/BlotKit/ImageOverlay.swift`**

```swift
import AppKit

public final class ImageOverlayView: NSView {
    private let image: NSImage

    public init(image: NSImage) {
        self.image = image
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.92).cgColor
    }

    public required init?(coder: NSCoder) { nil }

    public override var acceptsFirstResponder: Bool { true }

    public static func present(image: NSImage, in window: NSWindow) {
        guard let content = window.contentView else { return }
        let overlay = ImageOverlayView(image: image)
        overlay.frame = content.bounds
        overlay.autoresizingMask = [.width, .height]
        content.addSubview(overlay)
        window.makeFirstResponder(overlay)
    }

    public func dismiss() {
        removeFromSuperview()
    }

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let inset: CGFloat = 24
        let available = bounds.insetBy(dx: inset, dy: inset)
        guard available.width > 1, available.height > 1,
              image.size.width > 0, image.size.height > 0 else { return }
        let scale = min(available.width / image.size.width, available.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        let rect = NSRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        image.draw(in: rect)
    }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { dismiss(); return }
        super.keyDown(with: event)
    }

    public override func mouseDown(with event: NSEvent) {
        dismiss()
    }
}
```

- [ ] **Step 8: Run the full test suite**

Run: `./test.sh`
Expected: PASS. All earlier tests still green.

- [ ] **Step 9: Commit**

```bash
git add -A
git commit -m "feat(BlotKit): image cells, thumbnail cache, overlay viewer, resize keys"
```

---

### Task 11: Word completion controller

**Files:**
- Create: `Sources/BlotKit/CompletionController.swift`
- Modify: `Sources/BlotKit/EditorTextView.swift` (add `keyInterceptor`)
- Create: `Tests/BlotKitTests/CompletionControllerTests.swift`

**Interfaces:**
- Consumes: `WordIndex` from NoteCore; `EditorTextView`.
- Produces:
  - `public final class CompletionController: NSObject` with `init(textView: EditorTextView)`, `func scheduleRebuild()`, `func suggestions(forPrefix:) -> [String]`, `func handle(_ event: NSEvent) -> Bool`, `func dismiss()`, `var isVisible: Bool`
  - `EditorTextView.keyInterceptor: ((NSEvent) -> Bool)?`

- [ ] **Step 1: Write the failing tests**

```swift
import AppKit
import NoteCore
import Testing
@testable import BlotKit

final class CompletionControllerTests {
    private func makeEditor(_ text: String) -> EditorTextView {
        let editor = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        editor.textContainer?.containerSize = NSSize(width: 584, height: 4000)
        editor.string = text
        return editor
    }

    @Test func SuggestsWordsFromDocument() {
        let editor = makeEditor("mango mango banana")
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        #expect(controller.suggestions(forPrefix: "man") == ["mango"])
    }

    @Test func RequiresTwoCharacters() {
        let editor = makeEditor("mango")
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        #expect(controller.suggestions(forPrefix: "m") == [])
    }

    @Test func ExcludesTheWordBeingTyped() {
        let editor = makeEditor("mango")
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        #expect(controller.suggestions(forPrefix: "mango") == [])
    }

    @Test func PartialWordRangeIsDetectedAtCaret() {
        let editor = makeEditor("the mang")
        editor.setSelectedRange(NSRange(location: 8, length: 0))
        let controller = CompletionController(textView: editor)
        #expect(controller.currentPartialWord() == "mang")
    }

    @Test func PartialWordIsNilAtWhitespace() {
        let editor = makeEditor("the ")
        editor.setSelectedRange(NSRange(location: 4, length: 0))
        let controller = CompletionController(textView: editor)
        #expect(controller.currentPartialWord() == nil)
    }

    @Test func AcceptInsertsCompletionAndMovesCaret() {
        let editor = makeEditor("mango mango\nman")
        editor.setSelectedRange(NSRange(location: 15, length: 0))
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        controller.accept(completion: "mango")
        #expect(editor.string == "mango mango\nmango")
        #expect(editor.selectedRange() == NSRange(location: 17, length: 0))
    }

    @Test func MarkedTextSuppressesSuggestions() {
        let editor = makeEditor("mango")
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        let controller = CompletionController(textView: editor)
        controller.rebuildNow()
        #expect(!(controller.shouldShowPanel(hasMarkedText: true)))
        #expect(controller.shouldShowPanel(hasMarkedText: false))
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter CompletionControllerTests`
Expected: FAIL — `cannot find 'CompletionController' in scope`.

- [ ] **Step 3: Write `Sources/BlotKit/CompletionController.swift`**

```swift
import AppKit
import NoteCore

public final class CompletionController: NSObject {
    private unowned let textView: EditorTextView
    private var index = WordIndex()
    private var rebuildWork: DispatchWorkItem?
    private var panel: NSPanel?
    private var tableView: NSTableView?
    private var items: [String] = []
    private var partialRange: NSRange?

    public init(textView: EditorTextView) {
        self.textView = textView
        super.init()
        rebuildNow()
        textView.keyInterceptor = { [weak self] event in
            self?.handle(event) ?? false
        }
    }

    // MARK: - Index

    public func rebuildNow() {
        index.rebuild(from: textView.string)
    }

    public func scheduleRebuild() {
        rebuildWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.rebuildNow()
            self.updatePanel()
        }
        rebuildWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    public func suggestions(forPrefix prefix: String) -> [String] {
        guard prefix.count >= 2 else { return [] }
        return index.suggestions(for: prefix, limit: 8)
    }

    // MARK: - Word under the caret

    public func currentPartialWord() -> String? {
        let text = textView.string as NSString
        let caret = textView.selectedRange().location
        guard caret <= text.length else { return nil }

        var start = caret
        while start > 0, CompletionController.isWordCharacter(text.character(at: start - 1)) {
            start -= 1
        }
        guard start < caret else { return nil }
        return text.substring(with: NSRange(location: start, length: caret - start))
    }

    func currentPartialWordRange() -> NSRange? {
        guard let word = currentPartialWord() else { return nil }
        let caret = textView.selectedRange().location
        return NSRange(location: caret - (word as NSString).length, length: (word as NSString).length)
    }

    static func isWordCharacter(_ character: unichar) -> Bool {
        guard let scalar = UnicodeScalar(character) else { return false }
        return CharacterSet.alphanumerics.contains(scalar) || character == 0x5F
    }

    // MARK: - Presentation

    public func shouldShowPanel(hasMarkedText: Bool) -> Bool {
        guard !hasMarkedText else { return false }
        guard let word = currentPartialWord(), word.count >= 2 else { return false }
        return !suggestions(forPrefix: word).isEmpty
    }

    public func refresh() {
        scheduleRebuild()
        updatePanel()
    }

    private func updatePanel() {
        let hasMarked = textView.hasMarkedText()
        guard shouldShowPanel(hasMarkedText: hasMarked), let word = currentPartialWord() else {
            dismiss()
            return
        }
        items = suggestions(forPrefix: word)
        partialRange = currentPartialWordRange()
        showPanel()
    }

    private func showPanel() {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        tableView?.reloadData()
        guard let range = partialRange else { return }
        let caretRect = textView.firstRect(
            forCharacterRange: NSRange(location: range.location + range.length, length: 0),
            actualRange: nil
        )
        let height = CGFloat(min(items.count, 8)) * 20 + 4
        let origin = NSPoint(x: caretRect.minX, y: caretRect.minY - height)
        panel.setFrame(NSRect(x: origin.x, y: origin.y, width: 220, height: height), display: true)
        if panel.parent == nil {
            textView.window?.addChildWindow(panel, ordered: .above)
        }
        if let selected = tableView?.selectedRow, selected < 0, !items.isEmpty {
            tableView?.selectRowIndexes([0], byExtendingSelection: false)
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 160),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = true
        panel.hasShadow = false
        panel.backgroundColor = .controlBackgroundColor
        panel.animationBehavior = .none
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true

        let table = NSTableView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("word"))
        column.width = 200
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 20
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = false
        scroll.autoresizingMask = [.width, .height]
        scroll.frame = panel.contentView?.bounds ?? .zero
        panel.contentView?.addSubview(scroll)
        tableView = table
        return panel
    }

    @objc private func rowClicked() {
        guard let row = tableView?.clickedRow, row >= 0, row < items.count else { return }
        accept(completion: items[row])
    }

    // MARK: - Keys

    public func handle(_ event: NSEvent) -> Bool {
        guard isVisible else { return false }
        switch event.specialKey {
        case .some(.carriageReturn), .some(.enter), .some(.tab):
            accept(completion: selectedItem ?? items.first)
            return true
        case .some(.escape):
            dismiss()
            return true
        case .some(.downArrow):
            moveSelection(by: 1)
            return true
        case .some(.upArrow):
            moveSelection(by: -1)
            return true
        default:
            return false
        }
    }

    private var selectedItem: String? {
        guard let row = tableView?.selectedRow, row >= 0, row < items.count else { return nil }
        return items[row]
    }

    private func moveSelection(by delta: Int) {
        guard !items.isEmpty else { return }
        let current = tableView?.selectedRow ?? 0
        let next = min(max(0, current + delta), items.count - 1)
        tableView?.selectRowIndexes([next], byExtendingSelection: false)
    }

    public func accept(completion: String?) {
        guard let completion, let range = partialRange ?? currentPartialWordRange() else {
            dismiss()
            return
        }
        textView.insertText(completion, replacementRange: range)
        dismiss()
    }

    public var isVisible: Bool { panel?.parent != nil }

    public func dismiss() {
        panel?.parent?.removeChildWindow(panel!)
        panel?.orderOut(nil)
        items = []
    }
}

extension CompletionController: NSTableViewDataSource, NSTableViewDelegate {
    public func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    public func tableView(
        _ tableView: NSTableView,
        viewFor tableColumn: NSTableColumn?,
        row: Int
    ) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("cell")
        let label: NSTextField
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField {
            label = reused
        } else {
            label = NSTextField(labelWithString: "")
            label.identifier = identifier
            label.font = Theme.editorFont(size: 12, monospaced: false)
        }
        label.stringValue = items[row]
        return label
    }
}
```

- [ ] **Step 4: Add `keyInterceptor` to `EditorTextView`**

Add the property and route keys through it:

```swift
    public var keyInterceptor: ((NSEvent) -> Bool)?
```

At the top of `keyDown(with:)`, before the ⌥⌘ handling:

```swift
        if keyInterceptor?(event) == true { return }
```

And in `didChangeText`, after notifying the delegate, call the same interceptor hook through the delegate? No — the tab controller owns the completion controller and calls `refresh()` from its `editorTextDidChange`. Nothing else needed here.

- [ ] **Step 5: Run tests to verify they pass**

Run: `./test.sh --filter CompletionControllerTests`
Expected: PASS, 7 tests.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat(BlotKit): IME-safe word completion panel"
```

---

### Task 12: Autosave controller

**Files:**
- Create: `Sources/BlotKit/AutosaveController.swift`
- Create: `Tests/BlotKitTests/AutosaveControllerTests.swift`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `public final class AutosaveController { public init(debounce: TimeInterval = 0.8, periodic: TimeInterval = 5, save: @escaping () -> Void); public func markDirty(); public func flush(); public var isDirty: Bool; public func stop() }`

- [ ] **Step 1: Write the failing tests**

```swift
import Testing
@testable import BlotKit

final class AutosaveControllerTests {
    @MainActor
    @Test func MarkDirtyWritesAfterDebounce() async {
        var count = 0
        let controller = AutosaveController(debounce: 0.05, periodic: 100) { count += 1 }
        controller.markDirty()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(count == 1)
        #expect(controller.isDirty == false)
    }

    @MainActor
    @Test func RapidEditsProduceOneWrite() async {
        var count = 0
        let controller = AutosaveController(debounce: 0.1, periodic: 100) { count += 1 }
        for _ in 0..<10 {
            controller.markDirty()
            try? await Task.sleep(for: .milliseconds(5))
        }
        try? await Task.sleep(for: .milliseconds(300))
        #expect(count == 1)
    }

    @MainActor
    @Test func FlushSavesImmediatelyAndClearsDirty() {
        var count = 0
        let controller = AutosaveController(debounce: 100, periodic: 100) { count += 1 }
        controller.markDirty()
        controller.flush()
        #expect(count == 1)
        #expect(controller.isDirty == false)
    }

    @MainActor
    @Test func FlushWithoutDirtyDoesNotWrite() {
        var count = 0
        let controller = AutosaveController(debounce: 100, periodic: 100) { count += 1 }
        controller.flush()
        #expect(count == 0)
    }

    @MainActor
    @Test func StopPreventsPendingWrite() async {
        var count = 0
        let controller = AutosaveController(debounce: 0.05, periodic: 100) { count += 1 }
        controller.markDirty()
        controller.stop()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(count == 0)
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter AutosaveControllerTests`
Expected: FAIL — `cannot find 'AutosaveController' in scope`.

- [ ] **Step 3: Write `Sources/BlotKit/AutosaveController.swift`**

```swift
import Foundation

public final class AutosaveController {
    private let debounce: TimeInterval
    private let save: () -> Void
    private var pending: DispatchWorkItem?
    private var timer: Timer?
    private var stopped = false

    public private(set) var isDirty = false

    public init(debounce: TimeInterval = 0.8, periodic: TimeInterval = 5, save: @escaping () -> Void) {
        self.debounce = debounce
        self.save = save
        timer = Timer.scheduledTimer(withTimeInterval: periodic, repeats: true) { [weak self] _ in
            guard let self, self.isDirty else { return }
            self.writeNow()
        }
    }

    deinit {
        stop()
    }

    public func markDirty() {
        guard !stopped else { return }
        isDirty = true
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isDirty else { return }
            self.writeNow()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + debounce, execute: work)
    }

    public func flush() {
        guard !stopped, isDirty else { return }
        pending?.cancel()
        writeNow()
    }

    public func stop() {
        stopped = true
        pending?.cancel()
        pending = nil
        timer?.invalidate()
        timer = nil
    }

    private func writeNow() {
        isDirty = false
        save()
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `./test.sh --filter AutosaveControllerTests`
Expected: PASS, 5 tests.

- [ ] **Step 5: Commit**

```bash
git add -A
git commit -m "feat(BlotKit): debounced autosave controller"
```

---

### Task 13: Note store and session persistence

**Files:**
- Create: `Sources/BlotKit/NoteStore.swift`
- Create: `Sources/BlotKit/Session.swift`
- Create: `Tests/BlotKitTests/NoteStoreTests.swift`
- Create: `Tests/BlotKitTests/SessionTests.swift`

**Interfaces:**
- Consumes: `NotePackage` from NoteCore.
- Produces:
  - `public final class NoteStore { public init(folderURL: URL); public var folderURL: URL; public func ensureFolder() throws; public func createUntitled() throws -> NotePackage; public func open(url: URL) throws -> NotePackage }`
  - `public struct TabState: Codable, Equatable { public var path: String; public var caret: Int; public var selectionLength: Int; public var scrollX: Double; public var scrollY: Double; public var fontSize: Double }`
  - `public struct SessionState: Codable, Equatable { public var tabs: [TabState]; public var selectedIndex: Int }`
  - `public final class Session { public init(defaults: UserDefaults = .standard); public func load() -> SessionState?; public func save(_ state: SessionState); public func clear() }`

- [ ] **Step 1: Write the failing tests**

```swift
import NoteCore
import Testing
@testable import BlotKit

final class NoteStoreTests {
    private var root: URL!

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("blot-store-\(UUID().uuidString)")
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @Test func EnsureFolderCreatesDirectory() throws {
        let store = NoteStore(folderURL: root)
        try store.ensureFolder()
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)
    }

    @Test func CreateUntitledNumbersCollisions() throws {
        let store = NoteStore(folderURL: root)
        try store.ensureFolder()
        let first = try store.createUntitled()
        let second = try store.createUntitled()
        let third = try store.createUntitled()
        #expect(first.name == "Untitled")
        #expect(second.name == "Untitled 2")
        #expect(third.name == "Untitled 3")
    }

    @Test func CreateUntitledWritesAnEmptyReadableNote() throws {
        let store = NoteStore(folderURL: root)
        try store.ensureFolder()
        let package = try store.createUntitled()
        #expect(try package.load().note.blocks == [])
    }

    @Test func OpenRejectsNonPackage() throws {
        let store = NoteStore(folderURL: root)
        try store.ensureFolder()
        let file = root.appendingPathComponent("plain.note")
        try Data("x".utf8).write(to: file)
        #expect(throws: (any Error).self) {
            try store.open(url: file)
        }
    }
}

final class SessionTests {
    private var defaults: UserDefaults!
    private var suiteName: String!

    init() {
        suiteName = "blot-session-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func LoadReturnsNilWhenNothingSaved() {
        let session = Session(defaults: defaults)
        #expect(session.load() == nil)
    }

    @Test func RoundTrip() {
        let state = SessionState(
            tabs: [
                TabState(path: "/a.note", caret: 4, selectionLength: 0, scrollX: 0, scrollY: 120, fontSize: 13),
                TabState(path: "/b.note", caret: 0, selectionLength: 2, scrollX: 0, scrollY: 0, fontSize: 18),
            ],
            selectedIndex: 1
        )
        let session = Session(defaults: defaults)
        session.save(state)
        #expect(session.load() == state)
    }

    @Test func ClearRemovesState() {
        let session = Session(defaults: defaults)
        session.save(SessionState(tabs: [], selectedIndex: 0))
        session.clear()
        #expect(session.load() == nil)
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter "NoteStoreTests|SessionTests"`
Expected: FAIL — `cannot find 'NoteStore' in scope`.

- [ ] **Step 3: Write `Sources/BlotKit/NoteStore.swift`**

```swift
import Foundation
import NoteCore

public final class NoteStore {
    public private(set) var folderURL: URL

    public init(folderURL: URL) {
        self.folderURL = folderURL
    }

    public func ensureFolder() throws {
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
    }

    public func createUntitled() throws -> NotePackage {
        try ensureFolder()
        var index = 1
        while true {
            let name = index == 1 ? "Untitled" : "Untitled \(index)"
            let url = folderURL.appendingPathComponent("\(name).note")
            if !FileManager.default.fileExists(atPath: url.path) {
                let package = try NotePackage.create(at: url)
                try package.save(Note(blocks: []))
                return package
            }
            index += 1
        }
    }

    public func open(url: URL) throws -> NotePackage {
        try NotePackage(url: url)
    }

    public static var defaultFolderURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Blot/Notes", isDirectory: true)
    }
}
```

- [ ] **Step 4: Write `Sources/BlotKit/Session.swift`**

```swift
import Foundation

public struct TabState: Codable, Equatable {
    public var path: String
    public var caret: Int
    public var selectionLength: Int
    public var scrollX: Double
    public var scrollY: Double
    public var fontSize: Double

    public init(
        path: String,
        caret: Int,
        selectionLength: Int,
        scrollX: Double,
        scrollY: Double,
        fontSize: Double
    ) {
        self.path = path
        self.caret = caret
        self.selectionLength = selectionLength
        self.scrollX = scrollX
        self.scrollY = scrollY
        self.fontSize = fontSize
    }
}

public struct SessionState: Codable, Equatable {
    public var tabs: [TabState]
    public var selectedIndex: Int

    public init(tabs: [TabState], selectedIndex: Int) {
        self.tabs = tabs
        self.selectedIndex = selectedIndex
    }
}

public final class Session {
    private let key = "BlotSessionState"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> SessionState? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SessionState.self, from: data)
    }

    public func save(_ state: SessionState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: key)
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }
}
```

- [ ] **Step 5: Run tests to verify they pass**

Run: `./test.sh --filter "NoteStoreTests|SessionTests"`
Expected: PASS, 7 tests.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat(BlotKit): note store and session persistence"
```

---

### Task 14: Tab controller

**Files:**
- Create: `Sources/BlotKit/TabController.swift`
- Create: `Tests/BlotKitTests/TabControllerTests.swift`

**Interfaces:**
- Consumes: `NotePackage`, `Note`, `ImageDownscale` from NoteCore; `EditorTextView`, `ImageCache`, `CompletionController`, `AutosaveController`.
- Produces:
  - `public final class TabController: NSObject, EditorTextViewDelegate` with `init(package: NotePackage, fontSize: CGFloat, readOnly: Bool)`; `public let package`, `public let textView: EditorTextView`, `public let scrollView: NSScrollView`, `public func load() -> LoadedNote`, `public func saveNow()`, `public func flush()`, `public func teardown()`, `public var title: String`, `public var fontSize: CGFloat`, `public func captureState() -> TabState`, `public func restore(state: TabState)`

- [ ] **Step 1: Write the failing tests**

```swift
import AppKit
import NoteCore
import Testing
@testable import BlotKit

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

        #expect(tab.package.assetExists(hash: hash))
        let reloaded = try tab.package.load().note
        #expect(reloaded.imageHashes == [hash])
        let data = try tab.package.assetData(hash: hash)
        let size = ImageDownscaleResultSize.measure(data)
        #expect(max(size.0, size.1) == 4000)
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
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `./test.sh --filter TabControllerTests`
Expected: FAIL — `cannot find 'TabController' in scope`.

- [ ] **Step 3: Write `Sources/BlotKit/TabController.swift`**

```swift
import AppKit
import NoteCore

public final class TabController: NSObject, EditorTextViewDelegate {
    public let package: NotePackage
    public let textView: EditorTextView
    public let scrollView: NSScrollView
    public private(set) var readOnly: Bool

    private let cache: ImageCache
    private var autosave: AutosaveController?
    private var completion: CompletionController?
    private var loadedNote: Note = Note(blocks: [])

    public var onTextChange: (() -> Void)?

    public init(package: NotePackage, fontSize: CGFloat, readOnly: Bool) {
        self.package = package
        self.readOnly = readOnly
        self.cache = ImageCache(packageURL: package.url)
        self.scrollView = NSScrollView()
        self.textView = EditorTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        super.init()

        textView.editorDelegate = self
        textView.isReadOnly = readOnly
        textView.applyTheme(fontSize: fontSize, monospaced: Preferences.shared.monospacedFont)
        textView.isContinuousSpellCheckingEnabled = Preferences.shared.spellCheck
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = Preferences.shared.wordWrap

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Theme.backgroundColor()

        autosave = AutosaveController { [weak self] in self?.saveNow() }
        completion = CompletionController(textView: textView)
    }

    public var title: String { package.name }

    public var fontSize: CGFloat {
        get { textView.fontSize }
        set { textView.applyTheme(fontSize: newValue, monospaced: Preferences.shared.monospacedFont) }
    }

    @discardableResult
    public func load() -> LoadedNote {
        let loaded = (try? package.load()) ?? LoadedNote(note: Note(blocks: []))
        loadedNote = loaded.note
        if loaded.readOnly != nil {
            readOnly = true
            textView.isReadOnly = true
        }
        textView.setNote(loaded.note)
        return loaded
    }

    public func saveNow() {
        guard !readOnly else { return }
        let note = textView.noteContents()
        do {
            try package.save(note)
            loadedNote = note
        } catch {
            NSLog("Blot: save failed for \(package.url.path): \(error)")
        }
    }

    public func flush() {
        autosave?.flush()
    }

    public func teardown() {
        autosave?.stop()
        completion?.dismiss()
    }

    public func captureState() -> TabState {
        let origin = scrollView.contentView.bounds.origin
        let selection = textView.selectedRange()
        return TabState(
            path: package.url.path,
            caret: selection.location,
            selectionLength: selection.length,
            scrollX: Double(origin.x),
            scrollY: Double(origin.y),
            fontSize: Double(textView.fontSize)
        )
    }

    public func restore(state: TabState) {
        fontSize = CGFloat(state.fontSize)
        let length = (textView.string as NSString).length
        let location = min(state.caret, length)
        let selectionLength = min(state.selectionLength, max(0, length - location))
        textView.setSelectedRange(NSRange(location: location, length: selectionLength))
        scrollView.contentView.scroll(to: NSPoint(x: state.scrollX, y: state.scrollY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    // MARK: - EditorTextViewDelegate

    public func editorTextDidChange(_ editor: EditorTextView) {
        autosave?.markDirty()
        completion?.refresh()
        onTextChange?()
    }

    public func editor(_ editor: EditorTextView, storeImage data: Data) -> String? {
        let prepared: Data
        if let result = try? ImageDownscale.fit(data, maxDimension: Assets.maxPixelDimension),
           case .scaled(let scaled, _, _) = result {
            prepared = scaled
        } else {
            prepared = data
        }
        do {
            let hash = try package.writeAsset(prepared)
            saveNow()
            return hash
        } catch {
            NSLog("Blot: could not store image: \(error)")
            return nil
        }
    }

    public func editor(_ editor: EditorTextView, thumbnailFor hash: String) -> NSImage? {
        cache.thumbnail(hash: hash)
    }

    public func editor(_ editor: EditorTextView, fullImageFor hash: String) -> NSImage? {
        cache.fullImage(hash: hash)
    }

    public func editor(_ editor: EditorTextView, requestZoom hash: String) {
        guard let image = cache.fullImage(hash: hash), let window = textView.window else { return }
        ImageOverlayView.present(image: image, in: window)
    }
}
```

- [ ] **Step 4: Add a shared `Preferences` singleton used above**

Create `Sources/BlotKit/Preferences.swift`:

```swift
import AppKit
import NoteCore

public final class Preferences {
    public static let shared = Preferences()
    private let defaults = UserDefaults.standard

    public var notesFolderPath: String {
        get { defaults.string(forKey: "notesFolderPath") ?? NoteStore.defaultFolderURL.path }
        set { defaults.set(newValue, forKey: "notesFolderPath") }
    }

    public var notesFolderURL: URL { URL(fileURLWithPath: notesFolderPath) }

    public var fontSize: CGFloat {
        get {
            let value = defaults.double(forKey: "fontSize")
            return value > 0 ? CGFloat(value) : Theme.editorFontSize
        }
        set { defaults.set(Double(newValue), forKey: "fontSize") }
    }

    public var monospacedFont: Bool {
        get { defaults.object(forKey: "monospacedFont") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "monospacedFont") }
    }

    public var spellCheck: Bool {
        get { defaults.object(forKey: "spellCheck") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "spellCheck") }
    }

    public var wordWrap: Bool {
        get { defaults.object(forKey: "wordWrap") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "wordWrap") }
    }

    public enum Appearance: String {
        case system, light, dark
    }

    public var appearance: Appearance {
        get { Appearance(rawValue: defaults.string(forKey: "appearance") ?? "light") ?? .light }
        set { defaults.set(newValue.rawValue, forKey: "appearance") }
    }
}
```

- [ ] **Step 5: Run tests to verify they pass**

Run: `./test.sh --filter TabControllerTests`
Expected: PASS, 5 tests.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat(BlotKit): tab controller wiring editor, autosave, images"
```

---

### Task 15: Tab strip and main window

**Files:**
- Create: `Sources/BlotKit/TabStripView.swift`
- Create: `Sources/BlotKit/BannerView.swift`
- Create: `Sources/BlotKit/MainWindowController.swift`
- Modify: `Sources/BlotKit/AppDelegate.swift`

**Interfaces:**
- Consumes: `NoteStore`, `Session`, `TabController`, `EditorTextView`, `Deletion`.
- Produces:
  - `public protocol TabStripViewDelegate: AnyObject { func tabStripDidRequestNewTab(_ strip: TabStripView); func tabStrip(_ strip: TabStripView, didSelect index: Int); func tabStrip(_ strip: TabStripView, didClose index: Int); func tabStrip(_ strip: TabStripView, didRequestRename index: Int) }`
  - `public final class TabStripView: NSView { public weak var delegate: TabStripViewDelegate?; public func update(titles: [String], selectedIndex: Int) }`
  - `public final class MainWindowController: NSWindowController { public init(store: NoteStore); public func newTab(); public func closeCurrentTab(); public func moveToTrash(); public func nextTab(); public func previousTab(); public func selectTab(at index: Int) }`

- [ ] **Step 1: Write `Sources/BlotKit/TabStripView.swift`**

```swift
import AppKit

public protocol TabStripViewDelegate: AnyObject {
    func tabStripDidRequestNewTab(_ strip: TabStripView)
    func tabStrip(_ strip: TabStripView, didSelect index: Int)
    func tabStrip(_ strip: TabStripView, didClose index: Int)
    func tabStrip(_ strip: TabStripView, didRequestRename index: Int)
}

public final class TabStripView: NSView {
    public weak var delegate: TabStripViewDelegate?

    private var titles: [String] = []
    private var selectedIndex = 0
    private var hoveredIndex: Int?
    private let minTabWidth: CGFloat = 100
    private let maxTabWidth: CGFloat = 220
    private let newTabWidth: CGFloat = 28

    public override var isFlipped: Bool { true }

    public func update(titles: [String], selectedIndex: Int) {
        self.titles = titles
        self.selectedIndex = selectedIndex
        needsDisplay = true
        needsLayout = true
    }

    private var tabWidth: CGFloat {
        guard !titles.isEmpty else { return 0 }
        let available = bounds.width - newTabWidth
        return min(maxTabWidth, max(minTabWidth, available / CGFloat(titles.count)))
    }

    private func tabRect(_ index: Int) -> NSRect {
        NSRect(x: CGFloat(index) * tabWidth, y: 0, width: tabWidth, height: bounds.height)
    }

    private var newTabRect: NSRect {
        NSRect(x: CGFloat(titles.count) * tabWidth, y: 0, width: newTabWidth, height: bounds.height)
    }

    private func closeRect(_ index: Int) -> NSRect {
        let rect = tabRect(index)
        return NSRect(x: rect.maxX - 18, y: rect.midY - 6, width: 12, height: 12)
    }

    public override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()

        for (index, title) in titles.enumerated() {
            let rect = tabRect(index)
            let isSelected = index == selectedIndex
            (isSelected ? NSColor.textBackgroundColor : NSColor.windowBackgroundColor).setFill()
            rect.insetBy(dx: 0, dy: 2).fill()

            if index > 0 {
                NSColor.separatorColor.setFill()
                NSRect(x: rect.minX, y: 6, width: 1, height: rect.height - 12).fill()
            }

            let textRect = NSRect(x: rect.minX + 8, y: rect.midY - 8, width: rect.width - 34, height: 16)
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingMiddle
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12),
                .foregroundColor: isSelected
                    ? NSColor.labelColor
                    : NSColor.secondaryLabelColor,
                .paragraphStyle: style,
            ]
            (title as NSString).draw(in: textRect, withAttributes: attributes)

            if isSelected || hoveredIndex == index {
                NSColor.secondaryLabelColor.setStroke()
                let close = closeRect(index)
                let path = NSBezierPath()
                path.lineWidth = 1.2
                path.move(to: NSPoint(x: close.minX + 2, y: close.minY + 2))
                path.line(to: NSPoint(x: close.maxX - 2, y: close.maxY - 2))
                path.move(to: NSPoint(x: close.maxX - 2, y: close.minY + 2))
                path.line(to: NSPoint(x: close.minX + 2, y: close.maxY - 2))
                path.stroke()
            }
        }

        let plus = newTabRect
        NSColor.secondaryLabelColor.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1.2
        path.move(to: NSPoint(x: plus.midX - 5, y: plus.midY))
        path.line(to: NSPoint(x: plus.midX + 5, y: plus.midY))
        path.move(to: NSPoint(x: plus.midX, y: plus.midY - 5))
        path.line(to: NSPoint(x: plus.midX, y: plus.midY + 5))
        path.stroke()
    }

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if newTabRect.contains(point) {
            delegate?.tabStripDidRequestNewTab(self)
            return
        }
        for index in titles.indices where tabRect(index).contains(point) {
            if closeRect(index).insetBy(dx: -4, dy: -4).contains(point) {
                delegate?.tabStrip(self, didClose: index)
            } else if event.clickCount == 2 {
                delegate?.tabStrip(self, didRequestRename: index)
            } else {
                delegate?.tabStrip(self, didSelect: index)
            }
            return
        }
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    public override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let newHover = titles.indices.first { tabRect($0).contains(point) }
        if newHover != hoveredIndex {
            hoveredIndex = newHover
            needsDisplay = true
        }
    }

    public override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
        needsDisplay = true
    }
}
```

- [ ] **Step 2: Write `Sources/BlotKit/BannerView.swift`**

```swift
import AppKit

final class BannerView: NSView {
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.25).cgColor
        label.font = NSFont.systemFont(ofSize: 12)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ message: String, seconds: TimeInterval = 6) {
        label.stringValue = message
        isHidden = false
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.isHidden = true
        }
    }
}
```

- [ ] **Step 3: Write `Sources/BlotKit/MainWindowController.swift`**

```swift
import AppKit
import NoteCore

public final class MainWindowController: NSWindowController, NSWindowDelegate, TabStripViewDelegate {
    let store: NoteStore
    private let session = Session()
    var tabs: [TabController] = []
    var currentIndex = 0
    var closedTabURLs: [URL] = []
    var preferencesController: PreferencesWindowController?

    private let tabStrip = TabStripView()
    private let container = NSView()
    private let banner = BannerView()
    private var bannerHeight: NSLayoutConstraint!

    public init(store: NoteStore) {
        self.store = store
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.animationBehavior = .none
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "Blot"
        window.setFrameAutosaveName("BlotMainWindow")
        super.init(window: window)
        window.delegate = self
        buildChrome()
        restoreSession()
    }

    public required init?(coder: NSCoder) { nil }

    private func buildChrome() {
        guard let window, let content = window.contentView else { return }

        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = tabStrip
        accessory.layoutAttribute = .right
        tabStrip.delegate = self
        window.addTitlebarAccessoryViewController(accessory)
        tabStrip.frame = NSRect(x: 0, y: 0, width: 640, height: Theme.tabStripHeight)

        container.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(container)
        banner.translatesAutoresizingMaskIntoConstraints = false
        banner.isHidden = true
        content.addSubview(banner)

        bannerHeight = banner.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            container.topAnchor.constraint(equalTo: banner.bottomAnchor),
            container.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            banner.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            banner.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            banner.topAnchor.constraint(equalTo: content.topAnchor),
            bannerHeight,
        ])
    }

    // MARK: - Session

    private func restoreSession() {
        guard let state = session.load(), !state.tabs.isEmpty else {
            newTab()
            return
        }
        for tabState in state.tabs {
            let url = URL(fileURLWithPath: tabState.path)
            guard let package = try? store.open(url: url) else { continue }
            let tab = TabController(package: package, fontSize: Preferences.shared.fontSize, readOnly: false)
            let loaded = tab.load()
            tab.restore(state: tabState)
            tab.onTextChange = { [weak self] in self?.refreshTitles() }
            tabs.append(tab)
            if let bannerText = loaded.banner {
                showBanner(bannerText)
            }
        }
        if tabs.isEmpty {
            newTab()
        } else {
            currentIndex = min(state.selectedIndex, tabs.count - 1)
            showCurrentTab()
        }
    }

    private func persistSession() {
        for tab in tabs { tab.flush() }
        let state = SessionState(
            tabs: tabs.map { $0.captureState() },
            selectedIndex: currentIndex
        )
        session.save(state)
    }

    // MARK: - Tabs

    @objc public func newTab() {
        do {
            let package = try store.createUntitled()
            let tab = TabController(package: package, fontSize: Preferences.shared.fontSize, readOnly: false)
            tab.load()
            tab.onTextChange = { [weak self] in self?.refreshTitles() }
            tabs.append(tab)
            currentIndex = tabs.count - 1
            showCurrentTab()
        } catch {
            showBanner("Could not create a note: \(error.localizedDescription)")
        }
    }

    @objc public func closeCurrentTab() {
        guard tabs.indices.contains(currentIndex) else { return }
        let tab = tabs[currentIndex]
        let isEmptyUntitled = tab.title.hasPrefix("Untitled") && tab.textView.string.isEmpty
        tab.flush()
        tab.teardown()
        tabs.remove(at: currentIndex)

        if isEmptyUntitled {
            try? FileManager.default.removeItem(at: tab.package.url)
        } else {
            closedTabURLs.append(tab.package.url)
        }

        if tabs.isEmpty {
            newTab()
        } else {
            currentIndex = min(currentIndex, tabs.count - 1)
            showCurrentTab()
        }
    }

    @objc public func moveToTrash() {
        guard tabs.indices.contains(currentIndex) else { return }
        let tab = tabs[currentIndex]
        tab.flush()
        do {
            try Deletion.delete(contentsOf: tab.package.url)
            tab.teardown()
            tabs.remove(at: currentIndex)
            if tabs.isEmpty {
                newTab()
            } else {
                currentIndex = min(currentIndex, tabs.count - 1)
                showCurrentTab()
            }
        } catch {
            showBanner("Could not move the note to the Trash: \(error.localizedDescription)")
        }
    }

    @objc public func nextTab() {
        guard tabs.count > 1 else { return }
        selectTab(at: (currentIndex + 1) % tabs.count)
    }

    @objc public func previousTab() {
        guard tabs.count > 1 else { return }
        selectTab(at: (currentIndex - 1 + tabs.count) % tabs.count)
    }

    public func selectTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        tabs[currentIndex].flush()
        currentIndex = index
        showCurrentTab()
    }

    private func showCurrentTab() {
        guard tabs.indices.contains(currentIndex) else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        let scrollView = tabs[currentIndex].scrollView
        scrollView.frame = container.bounds
        scrollView.autoresizingMask = [.width, .height]
        container.addSubview(scrollView)
        window?.makeFirstResponder(tabs[currentIndex].textView)
        refreshTitles()
        updateWindowTitleForBanner()
    }

    private func refreshTitles() {
        tabStrip.update(titles: tabs.map(\.title), selectedIndex: currentIndex)
    }

    private func updateWindowTitleForBanner() {
        window?.title = tabs.indices.contains(currentIndex) ? tabs[currentIndex].title : "Blot"
    }

    private func showBanner(_ message: String) {
        banner.show(message)
        bannerHeight.constant = 24
    }

    // MARK: - TabStripViewDelegate

    public func tabStripDidRequestNewTab(_ strip: TabStripView) { newTab() }

    public func tabStrip(_ strip: TabStripView, didSelect index: Int) { selectTab(at: index) }

    public func tabStrip(_ strip: TabStripView, didClose index: Int) {
        selectTab(at: index)
        closeCurrentTab()
    }

    public func tabStrip(_ strip: TabStripView, didRequestRename index: Int) {
        guard tabs.indices.contains(index) else { return }
        let tab = tabs[index]

        let alert = NSAlert()
        alert.messageText = "Rename note"
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = tab.title
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != tab.title else { return }

        let destination = tab.package.url
            .deletingLastPathComponent()
            .appendingPathComponent("\(name).note", isDirectory: true)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            showBanner("A note named \"\(name)\" already exists.")
            return
        }

        let state = tab.captureState()
        tab.flush()
        tab.teardown()
        do {
            try FileManager.default.moveItem(at: tab.package.url, to: destination)
            let package = try store.open(url: destination)
            let replacement = TabController(
                package: package,
                fontSize: CGFloat(state.fontSize),
                readOnly: false
            )
            replacement.load()
            replacement.restore(state: state)
            replacement.onTextChange = { [weak self] in self?.refreshTitles() }
            tabs[index] = replacement
            selectTab(at: index)
        } catch {
            showBanner("Could not rename the note: \(error.localizedDescription)")
        }
    }

    public func flushAll() {
        for tab in tabs { tab.flush() }
    }

    public func windowDidResignKey(_ notification: Notification) {
        flushAll()
    }

    public func saveStateOnQuit() {
        persistSession()
    }
}
```

- [ ] **Step 4: Wire the window into the app delegate**

Replace `Sources/BlotKit/AppDelegate.swift`:

```swift
import AppKit
import NoteCore

public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windowController: MainWindowController?

    public override init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let store = NoteStore(folderURL: Preferences.shared.notesFolderURL)
        try? store.ensureFolder()

        let controller = MainWindowController(store: store)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        windowController = controller

        NSApp.activate(ignoringOtherApps: true)
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    public func applicationWillResignActive(_ notification: Notification) {
        windowController?.flushAll()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        windowController?.saveStateOnQuit()
    }
}
```

- [ ] **Step 5: Build and check for compile errors**

Run: `swift build`
Expected: `Build complete!`. There is no menu bar yet, so ⌘Q will not work;
quit with ⌘⌥Esc or `pkill Blot` until Task 16 installs the menus.

- [ ] **Step 6: Commit**

```bash
git add -A
git commit -m "feat(BlotKit): tab strip, banner and main window"
```

---

### Task 15b: UI check harness (Cap)

**Files:**
- Create: `Resources/demo/make_note.py`
- Create: `uicheck.sh`
- Modify: `Sources/BlotKit/AppDelegate.swift` (open `.note` files handed over by Finder)
- Modify: `Sources/BlotKit/MainWindowController.swift` (accept an external note URL)

**Interfaces:**
- Consumes: `MainWindowController`, `NotePackage`, the Cap CLI.
- Produces: `uicheck.sh [name]` → builds, seeds a demo note, launches Blot with it, captures the window to `.superpowers/sdd/snapshots/<name>.png`, quits the app.

Unit tests cannot see that an inline image sits on the baseline, that the tab strip clears the traffic lights, or that a completion popup lands under the caret. This task makes "look at it" a repeatable command instead of a manual ritual, using Cap window capture (screen-level capture is never used).

- [ ] **Step 1: Let the support directory be overridden**

In `Sources/BlotKit/NoteStore.swift`:

```swift
    public static var defaultFolderURL: URL {
        if let override = ProcessInfo.processInfo.environment["BLOT_SUPPORT_DIR"] {
            return URL(fileURLWithPath: override, isDirectory: true)
                .appendingPathComponent("Notes", isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Blot/Notes", isDirectory: true)
    }
```

and in `Sources/BlotKit/Session.swift`, so the harness cannot clobber the real session:

```swift
    public init(defaults: UserDefaults = .standard) {
        if let override = ProcessInfo.processInfo.environment["BLOT_SUPPORT_DIR"] {
            self.defaults = UserDefaults(suiteName: "blot.uicheck.\(override.hashValue)") ?? defaults
        } else {
            self.defaults = defaults
        }
    }
```

with the stored property declared simply as `private let defaults: UserDefaults`.

- [ ] **Step 2: Open notes handed over by Finder**

In `Sources/BlotKit/AppDelegate.swift` add:

```swift
    public func application(_ application: NSApplication, open urls: [URL]) {
        guard let controller = windowController else { return }
        for url in urls {
            controller.openNote(at: url)
        }
    }
```

In `Sources/BlotKit/MainWindowController.swift`, factor the body of `openDocument` into a reusable method:

```swift
    @objc public func openNote(at url: URL) {
        guard let package = try? store.open(url: url) else {
            showBanner("That is not a Blot note.")
            return
        }
        let tab = TabController(package: package, fontSize: Preferences.shared.fontSize, readOnly: false)
        tab.load()
        tab.onTextChange = { [weak self] in self?.refreshTitles() }
        tabs.append(tab)
        currentIndex = tabs.count - 1
        showCurrentTab()
    }

    @objc public func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openNote(at: url)
    }
```

- [ ] **Step 3: Write `Resources/demo/make_note.py`**

```python
#!/usr/bin/env python3
"""Writes a .note package with text and two images, for UI checks."""
import hashlib
import json
import os
import struct
import sys
import zlib


def png(width, height, rgb):
    def chunk(tag, payload):
        body = tag + payload
        return struct.pack(">I", len(payload)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    rows = b""
    for y in range(height):
        rows += b"\x00"
        shade = 0.75 + 0.25 * (y / max(1, height - 1))
        for _ in range(width):
            rows += bytes(int(c * shade) for c in rgb)
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", header)
            + chunk(b"IDAT", zlib.compress(rows, 6))
            + chunk(b"IEND", b""))


def main():
    root = sys.argv[1]
    assets = os.path.join(root, "assets")
    os.makedirs(assets, exist_ok=True)

    images = (png(640, 360, (38, 166, 154)), png(320, 480, (239, 143, 61)))
    hashes = []
    for data in images:
        digest = hashlib.sha256(data).hexdigest()
        with open(os.path.join(assets, digest + ".png"), "wb") as handle:
            handle.write(data)
        hashes.append(digest)

    note = {
        "version": 1,
        "blocks": [
            {"type": "text", "text": "UI check note\n\tindented line\n"},
            {"type": "image", "hash": hashes[0], "width": None},
            {"type": "text", "text": "text between two images\n"},
            {"type": "image", "hash": hashes[1], "width": 240},
            {"type": "text", "text": "after the last image\n"},
        ],
    }
    with open(os.path.join(root, "content"), "w") as handle:
        json.dump(note, handle, indent=2)


if __name__ == "__main__":
    main()
```

- [ ] **Step 4: Write `uicheck.sh`**

```sh
#!/bin/sh
set -eu

cd "$(dirname "$0")"

NAME=${1:-editor}
OUT=".superpowers/sdd/snapshots"
mkdir -p "$OUT"

./build.sh >/dev/null

WORK=$(mktemp -d)
NOTE="$WORK/UI Check.note"
python3 Resources/demo/make_note.py "$NOTE"

SUPPORT=$(mktemp -d)
BLOT_SUPPORT_DIR="$SUPPORT" "$PWD/Blot.app/Contents/MacOS/Blot" "$NOTE" &
APP_PID=$!
sleep 2

python3 - "$OUT/$NAME.png" <<'CAPTURE'
import json
import subprocess
import sys
import time

out = sys.argv[1]
for _ in range(24):
    raw = subprocess.run(["cap", "targets", "windows", "--json"],
                         capture_output=True, text=True).stdout
    windows = [w for w in json.loads(raw) if w.get("ownerName") == "Blot"]
    if windows:
        window_id = str(windows[0]["id"])
        result = subprocess.run(
            ["cap", "screenshot", "--window", window_id, "--path", out, "--json"],
            capture_output=True, text=True,
        )
        print(result.stdout.strip() or result.stderr.strip())
        sys.exit(0 if result.returncode == 0 else 1)
    time.sleep(0.5)

print("Blot window not found", file=sys.stderr)
sys.exit(1)
CAPTURE

kill "$APP_PID" 2>/dev/null || true
rm -rf "$SUPPORT" "$WORK"
echo "captured $OUT/$NAME.png"
```

- [ ] **Step 5: Run it and look at the result**

Run: `chmod +x uicheck.sh && ./uicheck.sh editor`
Expected: `captured .superpowers/sdd/snapshots/editor.png`, and `~/Library/Application Support/Blot` untouched (check its modification time before and after). Open the PNG and judge:

1. The two images sit under their own lines, not overlapping text, left edge aligned with the text column.
2. The wide image is capped to the text width; the 240 pt one is narrower and keeps its aspect ratio.
3. The tab strip clears the traffic lights and shows `UI Check`.
4. Nothing is clipped at the window edge.

- [ ] **Step 6: Fix what the capture exposes**

If an image overlaps text, adjust `ImageAttachmentCell.cellFrame` (height from the image, origin above the baseline). If the tab strip collides with the traffic lights, change the titlebar accessory's `layoutAttribute` or inset the strip. Re-run `./uicheck.sh editor` until all four checks pass, and record the final image path in your report.

- [ ] **Step 7: Commit**

```bash
git add Resources/demo/make_note.py uicheck.sh Sources/BlotKit/AppDelegate.swift Sources/BlotKit/MainWindowController.swift
git commit -m "chore: Cap-based UI check harness for visual verification"
```

---

### Task 16: Menus, preferences window, appearance

**Files:**
- Create: `Sources/BlotKit/Menus.swift`
- Create: `Sources/BlotKit/PreferencesWindow.swift`
- Modify: `Sources/BlotKit/AppDelegate.swift` (appearance application)

**Interfaces:**
- Consumes: `MainWindowController`, `Preferences`.
- Produces:
  - `public enum Menus { public static func install(target: MainWindowController) }`
  - `public final class PreferencesWindowController: NSWindowController { public convenience init() }`

- [ ] **Step 1: Write `Sources/BlotKit/Menus.swift`**

```swift
import AppKit

public enum Menus {
    public static func install(target: MainWindowController) {
        let mainMenu = NSMenu()

        // App menu
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Blot", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Preferences…", action: #selector(MainWindowController.showPreferences(_:)), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Blot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        // File
        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New Note", action: #selector(MainWindowController.newTab), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "Open…", action: #selector(MainWindowController.openDocument(_:)), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Save", action: #selector(MainWindowController.saveCurrentTab(_:)), keyEquivalent: "s")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Tab", action: #selector(MainWindowController.closeCurrentTab), keyEquivalent: "w")
        fileMenu.addItem(withTitle: "Reopen Closed Tab", action: #selector(MainWindowController.reopenClosedTab(_:)), keyEquivalent: "T")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Move Note to Trash", action: #selector(MainWindowController.moveToTrash), keyEquivalent: "\u{8}")
        fileMenu.addItem(withTitle: "Reveal in Finder", action: #selector(MainWindowController.revealCurrentNote(_:)), keyEquivalent: "r")
        fileItem.submenu = fileMenu

        // Edit
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Find…", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f")
        editMenu.addItem(withTitle: "Find Next", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "g")
        editMenu.addItem(withTitle: "Find Previous", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "G")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Indent", action: #selector(EditorTextView.indentSelection(_:)), keyEquivalent: "]")
        editMenu.addItem(withTitle: "Outdent", action: #selector(EditorTextView.outdentSelection(_:)), keyEquivalent: "[")
        editItem.submenu = editMenu

        // View
        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Zoom In", action: #selector(MainWindowController.zoomIn(_:)), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Zoom Out", action: #selector(MainWindowController.zoomOut(_:)), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "Actual Size", action: #selector(MainWindowController.actualSize(_:)), keyEquivalent: "0")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Larger Image", action: #selector(MainWindowController.growImage(_:)), keyEquivalent: String(UnicodeScalar(NSDownArrowFunctionKey)!))
        viewMenu.addItem(withTitle: "Smaller Image", action: #selector(MainWindowController.shrinkImage(_:)), keyEquivalent: String(UnicodeScalar(NSUpArrowFunctionKey)!))
        viewMenu.addItem(.separator())
        for (title, value) in [("Light", "light"), ("Dark", "dark"), ("System", "system")] {
            let item = NSMenuItem(title: title, action: #selector(MainWindowController.setAppearance(_:)), keyEquivalent: "")
            item.representedObject = value
            viewMenu.addItem(item)
        }
        viewItem.submenu = viewMenu

        // Window
        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Next Tab", action: #selector(MainWindowController.nextTab), keyEquivalent: String(UnicodeScalar(NSRightArrowFunctionKey)!))
        windowMenu.addItem(withTitle: "Previous Tab", action: #selector(MainWindowController.previousTab), keyEquivalent: String(UnicodeScalar(NSLeftArrowFunctionKey)!))
        for index in 1...9 {
            windowMenu.addItem(
                withTitle: "Tab \(index)",
                action: #selector(MainWindowController.selectTabByNumber(_:)),
                keyEquivalent: "\(index)"
            ).tag = index
        }
        windowItem.submenu = windowMenu
        NSApp.windowsMenu = windowMenu

        // ⌘⌫ and ⌥⌘←/→ keyboard equivalents
        fileMenu.item(withTitle: "Move Note to Trash")?.keyEquivalentModifierMask = [.command]
        windowMenu.item(withTitle: "Next Tab")?.keyEquivalentModifierMask = [.command, .option]
        windowMenu.item(withTitle: "Previous Tab")?.keyEquivalentModifierMask = [.command, .option]
        for index in 1...9 {
            windowMenu.item(withTitle: "Tab \(index)")?.keyEquivalentModifierMask = [.command]
        }
        viewMenu.item(withTitle: "Larger Image")?.keyEquivalentModifierMask = [.command, .option]
        viewMenu.item(withTitle: "Smaller Image")?.keyEquivalentModifierMask = [.command, .option]

        NSApp.mainMenu = mainMenu
    }
}
```

- [ ] **Step 2: Write `Sources/BlotKit/PreferencesWindow.swift`**

```swift
import AppKit
import NoteCore

public final class PreferencesWindowController: NSWindowController {
    public convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Blot Preferences"
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
        self.init(window: window)
        buildUI()
    }

    private let folderField = NSTextField(labelWithString: "")
    private let sizeSlider = NSSlider(value: 13, minValue: 9, maxValue: 32, target: nil, action: nil)
    private let sizeLabel = NSTextField(labelWithString: "13 pt")
    private let monoCheckbox = NSButton(checkboxWithTitle: "Monospaced font", target: nil, action: nil)
    private let wrapCheckbox = NSButton(checkboxWithTitle: "Word wrap", target: nil, action: nil)
    private let spellCheckbox = NSButton(checkboxWithTitle: "Check spelling", target: nil, action: nil)
    private let appearancePopup = NSPopUpButton()

    private func buildUI() {
        guard let content = window?.contentView else { return }
        let prefs = Preferences.shared

        folderField.stringValue = prefs.notesFolderPath
        folderField.lineBreakMode = .byTruncatingMiddle

        let chooseButton = NSButton(title: "Choose…", target: self, action: #selector(chooseFolder))
        sizeSlider.target = self
        sizeSlider.action = #selector(sizeChanged)
        sizeSlider.doubleValue = Double(prefs.fontSize)
        sizeLabel.stringValue = "\(Int(prefs.fontSize)) pt"
        monoCheckbox.state = prefs.monospacedFont ? .on : .off
        monoCheckbox.target = self
        monoCheckbox.action = #selector(toggleMonospaced)
        wrapCheckbox.state = prefs.wordWrap ? .on : .off
        wrapCheckbox.target = self
        wrapCheckbox.action = #selector(toggleWrap)
        spellCheckbox.state = prefs.spellCheck ? .on : .off
        spellCheckbox.target = self
        spellCheckbox.action = #selector(toggleSpellCheck)
        appearancePopup.addItems(withTitles: ["Light", "Dark", "System"])
        appearancePopup.selectItem(
            at: ["light", "dark", "system"].firstIndex(of: prefs.appearance.rawValue) ?? 0
        )
        appearancePopup.target = self
        appearancePopup.action = #selector(appearanceChanged)

        let rows: [[NSView]] = [
            [NSTextField(labelWithString: "Notes folder"), folderField, chooseButton],
            [NSTextField(labelWithString: "Default size"), sizeSlider, sizeLabel],
            [NSView(), monoCheckbox],
            [NSView(), wrapCheckbox],
            [NSView(), spellCheckbox],
            [NSTextField(labelWithString: "Appearance"), appearancePopup],
        ]

        let grid = NSStackView()
        grid.orientation = .vertical
        grid.alignment = .leading
        grid.spacing = 12
        grid.translatesAutoresizingMaskIntoConstraints = false
        for row in rows {
            let line = NSStackView(views: row)
            line.orientation = .horizontal
            line.spacing = 8
            grid.addArrangedSubview(line)
        }
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -18),
            folderField.widthAnchor.constraint(greaterThanOrEqualToConstant: 260),
            sizeSlider.widthAnchor.constraint(equalToConstant: 180),
        ])
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Preferences.shared.notesFolderPath = url.path
        folderField.stringValue = url.path
    }

    @objc private func sizeChanged() {
        let value = CGFloat(sizeSlider.doubleValue.rounded())
        Preferences.shared.fontSize = value
        sizeLabel.stringValue = "\(Int(value)) pt"
    }

    @objc private func toggleMonospaced() {
        Preferences.shared.monospacedFont = monoCheckbox.state == .on
    }

    @objc private func toggleWrap() {
        Preferences.shared.wordWrap = wrapCheckbox.state == .on
    }

    @objc private func toggleSpellCheck() {
        Preferences.shared.spellCheck = spellCheckbox.state == .on
    }

    @objc private func appearanceChanged() {
        let values = ["light", "dark", "system"]
        Preferences.shared.appearance = Preferences.Appearance(rawValue: values[appearancePopup.indexOfSelectedItem]) ?? .system
        AppDelegate.applyAppearance()
    }
}
```

- [ ] **Step 3: Add the menu-target methods to `MainWindowController`**

These go **inside** the `MainWindowController` class body, immediately before
`saveStateOnQuit()`. Every one is `@objc` so the menu items, which have a nil
target, reach them through the responder chain (the window's delegate is the
controller, set in Task 15).

```swift
    public var currentTab: TabController? {
        tabs.indices.contains(currentIndex) ? tabs[currentIndex] : nil
    }

    @objc public func showPreferences(_ sender: Any?) {
        if preferencesController == nil {
            preferencesController = PreferencesWindowController()
        }
        preferencesController?.showWindow(nil)
        preferencesController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc public func saveCurrentTab(_ sender: Any?) { currentTab?.saveNow() }

    @objc public func zoomIn(_ sender: Any?) {
        guard let tab = currentTab else { return }
        tab.fontSize = min(32, tab.fontSize + 1)
    }

    @objc public func zoomOut(_ sender: Any?) {
        guard let tab = currentTab else { return }
        tab.fontSize = max(9, tab.fontSize - 1)
    }

    @objc public func actualSize(_ sender: Any?) {
        currentTab?.fontSize = Preferences.shared.fontSize
    }

    @objc public func growImage(_ sender: Any?) { currentTab?.textView.resizeImageInPlace(factor: 1.1) }

    @objc public func shrinkImage(_ sender: Any?) { currentTab?.textView.resizeImageInPlace(factor: 0.9) }

    @objc public func setAppearance(_ sender: NSMenuItem) {
        let value = (sender.representedObject as? String) ?? "system"
        Preferences.shared.appearance = Preferences.Appearance(rawValue: value) ?? .system
        AppDelegate.applyAppearance()
    }

    @objc public func selectTabByNumber(_ sender: NSMenuItem) {
        selectTab(at: sender.tag - 1)
    }

    @objc public func revealCurrentNote(_ sender: Any?) {
        guard let url = currentTab?.package.url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc public func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = []
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let package = try? store.open(url: url) else {
            showBanner("That is not a Blot note.")
            return
        }
        let tab = TabController(package: package, fontSize: Preferences.shared.fontSize, readOnly: false)
        tab.load()
        tab.onTextChange = { [weak self] in self?.refreshTitles() }
        tabs.append(tab)
        currentIndex = tabs.count - 1
        showCurrentTab()
    }

    @objc public func reopenClosedTab(_ sender: Any?) {
        while let url = closedTabURLs.popLast() {
            guard let package = try? store.open(url: url) else { continue }
            let tab = TabController(package: package, fontSize: Preferences.shared.fontSize, readOnly: false)
            tab.load()
            tab.onTextChange = { [weak self] in self?.refreshTitles() }
            tabs.append(tab)
            currentIndex = tabs.count - 1
            showCurrentTab()
            return
        }
    }
```

The extension above is deliberately not an extension: the methods need the
class's stored properties, which Task 15 already declares without `private`.

- [ ] **Step 4: Add appearance handling to `AppDelegate`**

```swift
    public static func applyAppearance() {
        switch Preferences.shared.appearance {
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case .system: NSApp.appearance = nil
        }
    }
```

Call `AppDelegate.applyAppearance()` at the top of `applicationDidFinishLaunching`.

- [ ] **Step 5: Install the menus in the app delegate**

In `Sources/BlotKit/AppDelegate.swift`, add this line at the end of
`applicationDidFinishLaunching`, just before `NSApp.activate`:

```swift
        Menus.install(target: controller)
```

- [ ] **Step 6: Build and launch**

Run: `./build.sh && open Blot.app`
Expected: window opens with a tab strip showing one "Untitled" tab, and the menu
bar shows Blot / File / Edit / View / Window.

- [ ] **Step 7: Manual check of every shortcut**

1. ⌘N adds a tab named "Untitled 2".
2. ⌥⌘→ and ⌥⌘← move between tabs.
3. ⌘1 and ⌘2 jump to tabs.
4. ⌘W closes the current tab; closing the last tab yields a fresh untitled note.
5. Tab inserts an indent, ⇧Tab removes it, ⌘] / ⌘[ indent and outdent a selection.
6. ⌘, opens Preferences.

- [ ] **Step 8: Capture the menu bar and preferences window**

Run `./uicheck.sh menus`, then while the preferences window is open capture it too (`cap targets windows --json`, then `cap screenshot --window <id> --path .superpowers/sdd/snapshots/preferences.png --json`). Judge: the menu bar shows Blot / File / Edit / View / Window; Preferences is one small window with three labelled groups, no tabs, no animation; every control is reachable without scrolling.

- [ ] **Step 9: Commit**

```bash
git add -A
git commit -m "feat(BlotKit): menus, preferences, appearance"
```

---

### Task 17: Final assembly, icon, acceptance run

**Files:**
- Modify: `build.sh`
- Create: `Resources/README.md` (note about the icon)
- Modify: `Sources/BlotKit/EditorTextView.swift` (context menu for images)

**Interfaces:**
- Consumes: everything.
- Produces: a shippable local `Blot.app`.

- [ ] **Step 1: Add the image context menu**

In `EditorTextView`, override `menu(for:)`:

```swift
    public override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let containerPoint = NSPoint(
            x: point.x - textContainerInset.width,
            y: point.y - textContainerInset.height
        )
        let index = characterIndexForInsertion(at: containerPoint)
        guard attachment(at: index) != nil else { return super.menu(for: event) }

        let menu = NSMenu()
        menu.addItem(withTitle: "Larger", action: #selector(MainWindowController.growImage(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Smaller", action: #selector(MainWindowController.shrinkImage(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Fit to Width", action: #selector(EditorTextView.fitImageToWidth), keyEquivalent: "")
        menu.addItem(withTitle: "Open Full Size", action: #selector(EditorTextView.openFullSize), keyEquivalent: "")
        return menu
    }

    @objc public func openFullSize() {
        guard let (attachment, _) = attachmentAtCaret() else { return }
        editorDelegate?.editor(self, requestZoom: attachment.assetHash)
    }
```

Make `fitImageToWidth` `@objc`.

- [ ] **Step 2: Note about the icon**

Write `Resources/README.md`:

```markdown
# Resources

`AppIcon.icns` is optional. Without it the app shows the generic application
icon. To add one: create a 1024×1024 PNG, then

    mkdir Blot.iconset
    sips -z 512 512 icon.png --out Blot.iconset/icon_512x512.png
    iconutil -c icns Blot.iconset -o Resources/AppIcon.icns

`build.sh` copies the file when it exists.
```

- [ ] **Step 3: Copy the icon when present**

In `build.sh`, after copying `Info.plist`:

```sh
if [ -f Resources/AppIcon.icns ]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" 2>/dev/null || true
fi
```

- [ ] **Step 4: Run the whole test suite**

Run: `./test.sh`
Expected: PASS, every test from tasks 1–16.

- [ ] **Step 5: Build the visual acceptance set**

Run `./uicheck.sh acceptance` and keep the PNG. Then, with the app still open, capture the completion popup after typing three characters of a word that appears later in the note (`completion.png`), and the zoom overlay after double-clicking an image (`zoom.png`). Every capture is a single window, never the screen. Review all three images and list anything that looks wrong before running the manual checklist.

- [ ] **Step 6: Run the acceptance script from the spec**

Run `./build.sh && open Blot.app`, then walk the ten checks in the spec's
"Testing → Manual acceptance script". Record the result of each with timings
measured by hand:

1. Cold launch with a restored session, timed with a stopwatch from click to
   visible text.
2. Twenty screenshots pasted into one note.
3. ⌘Q mid-typing, relaunch, no loss beyond the last second.
4. Fifty images, check Activity Monitor RSS and open the full-size viewer once.
5. Vietnamese Telex typing for a minute.
6. A word used later in the note appears in the completion list.
7. Select all, delete, ⌘Z restores; confirm `content.bak` exists.
8. `pkill -9 Blot` while typing, relaunch, note opens.
9. Zoom one tab, open a new tab, relaunch.
10. ⌘⌫ moves a note to Finder's Trash; "Put Back" restores it with images.

Any check that fails becomes a bug task before this one is marked complete.

- [ ] **Step 7: Measure the bundle**

Run: `du -sh Blot.app && ls -lh Blot.app/Contents/MacOS/Blot`
Expected: bundle under 3 MB, executable under 2 MB.

- [ ] **Step 8: Commit**

```bash
git add -A
git commit -m "chore: build assembly, icon hook, acceptance run"
```

---

## Notes for the implementer

- Tasks 1–8 produce no visible app. That is expected; the first time you can
  paste a screenshot is Task 14.
- If TextKit 1 misbehaves with attachments at Task 10 step 9 (images drawing at
  the wrong baseline, or the line fragment not growing), the fix is in
  `ImageAttachmentCell.cellFrame` — return a rect whose height equals the image
  height and whose `y` is `-height + 2`. Do not switch to TextKit 2 to solve
  this; the spike in the spec says TextKit 1 first.
- `characterIndexForInsertion(at:)` takes view coordinates minus the text
  container inset. Verify the double-click hit test by hand at Task 10 and
  adjust the point math if the zoom overlay opens when double-clicking text.
- Never call `saveNow()` from inside `didChangeText`; that is what the debounce
  is for. Image paste is the one exception because it writes a new asset file.
- Every `try` that can fail in the UI path must end in a banner, never a silent
  `try?`. The only acceptable silent failures are `content.bak` creation and
  asset garbage collection.
