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
           let wrapper = FileWrapper(serializedRepresentation: rtfd) {
            for child in (wrapper.fileWrappers ?? [:]).values {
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
