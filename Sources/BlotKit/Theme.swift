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
