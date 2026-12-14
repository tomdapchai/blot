import AppKit

final class BannerView: NSView {
    private let label = NSTextField(labelWithString: "")
    /// Called once the banner has hidden itself, so the window can collapse the
    /// row it occupies instead of leaving the editor pushed down by a blank strip.
    var onHide: (() -> Void)?

    /// Counts `show` calls so an earlier banner's timer cannot hide a later one.
    private var generation = 0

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
        generation += 1
        let shown = generation
        label.stringValue = message
        isHidden = false
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.generation == shown else { return }
            self.isHidden = true
            self.onHide?()
        }
    }
}
