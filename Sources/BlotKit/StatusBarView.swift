import AppKit

/// A one-line bar along the bottom of the window, in the spirit of
/// NotepadNext's status bar: where the caret is, how long the note is.
public final class StatusBarView: NSView {
    private let label = NSTextField(labelWithString: "")

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        label.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        label.textColor = NSColor(white: 0.35, alpha: 1)
        label.alignment = .right
        label.lineBreakMode = .byTruncatingHead
        addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
        ])
    }

    public required init?(coder: NSCoder) { nil }

    public override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.96, alpha: 1).setFill()
        bounds.fill()
        NSColor(white: 0.86, alpha: 1).setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    public func update(text: String) {
        label.stringValue = text
    }
}
