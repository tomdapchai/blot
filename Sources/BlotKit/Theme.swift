import AppKit

public enum Theme {
    public static let editorFontSize: CGFloat = 13
    public static let tabStripHeight: CGFloat = 28
    /// Vertical padding above the first and below the last line.
    public static let textInset: CGFloat = 8
    /// Gap between the gutter separator and the text column.
    public static let textLeftPadding: CGFloat = 10
    /// Small breathing room on the right edge so text never touches the edge
    /// or an overlay scroller.
    public static let textRightPadding: CGFloat = 14
    /// Inner padding of the line-number gutter around the digits.
    public static let gutterPadding: CGFloat = 16

    public static func editorFont(size: CGFloat, monospaced: Bool) -> NSFont {
        if monospaced {
            return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        }
        return NSFont.systemFont(ofSize: size)
    }

    /// Resolves an explicit family selection, falling back to the system
    /// defaults when the family is empty or not installed on this machine.
    public static func editorFont(size: CGFloat, family: String?, monospaced: Bool) -> NSFont {
        if let family, !family.isEmpty,
           let font = NSFontManager.shared.font(
               withFamily: family, traits: [], weight: 5, size: size
           ) {
            return font
        }
        return editorFont(size: size, monospaced: monospaced)
    }

    public static func textColor() -> NSColor { .textColor }
    public static func backgroundColor() -> NSColor { .textBackgroundColor }

    /// A colour that resolves against the view's effective appearance.
    public static func adaptive(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        }
    }

    public static func gutterBackgroundColor() -> NSColor {
        adaptive(light: NSColor(white: 0.96, alpha: 1), dark: NSColor(white: 0.155, alpha: 1))
    }

    public static func gutterSeparatorColor() -> NSColor {
        adaptive(light: NSColor(white: 0.86, alpha: 1), dark: NSColor(white: 0.25, alpha: 1))
    }

    public static func lineNumberColor() -> NSColor {
        adaptive(light: NSColor(white: 0.55, alpha: 1), dark: NSColor(white: 0.6, alpha: 1))
    }

    /// The dark grey window header (titlebar) and footer share this colour in
    /// both light and dark appearance.
    public static func headerBackgroundColor() -> NSColor {
        NSColor(white: 0.19, alpha: 1)
    }

    public static func statusBarBackgroundColor() -> NSColor {
        NSColor(white: 0.19, alpha: 1)
    }

    public static func statusBarSeparatorColor() -> NSColor {
        NSColor(white: 0.30, alpha: 1)
    }

    public static func statusBarTextColor() -> NSColor {
        NSColor(white: 0.82, alpha: 1)
    }

    /// Subtle band behind the visual line holding the caret, as a typing aid.
    public static func currentLineColor() -> NSColor {
        adaptive(
            light: NSColor(calibratedRed: 0.94, green: 0.955, blue: 1.0, alpha: 1),
            dark: NSColor(white: 0.185, alpha: 1)
        )
    }
}
