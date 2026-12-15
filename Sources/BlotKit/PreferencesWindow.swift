import AppKit
import NoteCore

public final class PreferencesWindowController: NSWindowController {
    public convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 392),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Blot Preferences"
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
        window.appearance = AppDelegate.storedAppearance()
        self.init(window: window)
        buildUI()
        window.setContentSize(NSSize(width: 460, height: 392))
        window.center()
    }

    private let folderField = NSTextField(labelWithString: "")
    private let sizeSlider = NSSlider(value: 13, minValue: 9, maxValue: 32, target: nil, action: nil)
    private let sizeLabel = NSTextField(labelWithString: "13 pt")
    private let scrollSlider = NSSlider(value: 1.5, minValue: 0.5, maxValue: 3.0, target: nil, action: nil)
    private let scrollLabel = NSTextField(labelWithString: "1.5×")
    private let fontPopup = NSPopUpButton()
    private let fontFamilies: [String] = NSFontManager.shared.availableFontFamilies
        .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    private let wrapCheckbox = NSButton(checkboxWithTitle: "Word wrap", target: nil, action: nil)
    private let spellCheckbox = NSButton(checkboxWithTitle: "Check spelling", target: nil, action: nil)
    private let lineNumbersCheckbox = NSButton(checkboxWithTitle: "Show line numbers", target: nil, action: nil)
    private let autoCompleteCheckbox = NSButton(checkboxWithTitle: "Suggest words while typing", target: nil, action: nil)
    private let appearancePopup = NSPopUpButton()

    public override func showWindow(_ sender: Any?) {
        refreshFromPreferences()
        super.showWindow(sender)
    }

    private func refreshFromPreferences() {
        let prefs = Preferences.shared
        folderField.stringValue = prefs.notesFolderPath
        sizeSlider.doubleValue = Double(prefs.fontSize)
        sizeLabel.stringValue = "\(Int(prefs.fontSize)) pt"
        scrollSlider.doubleValue = prefs.scrollSpeed
        scrollLabel.stringValue = formatSpeed(prefs.scrollSpeed)
        let selectedFont: Int
        if prefs.fontFamily.isEmpty {
            selectedFont = prefs.monospacedFont ? 0 : 1
        } else if let index = fontFamilies.firstIndex(of: prefs.fontFamily) {
            selectedFont = index + 2
        } else {
            selectedFont = 0
        }
        fontPopup.selectItem(at: selectedFont)
        wrapCheckbox.state = prefs.wordWrap ? .on : .off
        spellCheckbox.state = prefs.spellCheck ? .on : .off
        lineNumbersCheckbox.state = prefs.showLineNumbers ? .on : .off
        autoCompleteCheckbox.state = prefs.autoComplete ? .on : .off
        appearancePopup.selectItem(
            at: ["light", "dark", "system"].firstIndex(of: prefs.appearance.rawValue) ?? 0
        )
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }

        folderField.lineBreakMode = .byTruncatingMiddle
        folderField.maximumNumberOfLines = 1
        folderField.usesSingleLineMode = true
        folderField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let chooseButton = NSButton(title: "Choose…", target: self, action: #selector(chooseFolder))
        sizeSlider.target = self
        sizeSlider.action = #selector(sizeChanged)
        scrollSlider.target = self
        scrollSlider.action = #selector(scrollSpeedChanged)
        fontPopup.addItems(withTitles: ["System Monospaced", "System"] + fontFamilies)
        fontPopup.target = self
        fontPopup.action = #selector(fontChanged)
        wrapCheckbox.target = self
        wrapCheckbox.action = #selector(toggleWrap)
        spellCheckbox.target = self
        spellCheckbox.action = #selector(toggleSpellCheck)
        lineNumbersCheckbox.target = self
        lineNumbersCheckbox.action = #selector(toggleLineNumbers)
        autoCompleteCheckbox.target = self
        autoCompleteCheckbox.action = #selector(toggleAutoComplete)
        appearancePopup.addItems(withTitles: ["Light", "Dark", "System"])
        appearancePopup.target = self
        appearancePopup.action = #selector(appearanceChanged)

        func header(_ title: String) -> NSTextField {
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = .secondaryLabelColor
            return label
        }

        func row(_ views: [NSView]) -> NSStackView {
            let line = NSStackView(views: views)
            line.orientation = .horizontal
            line.alignment = .centerY
            line.spacing = 8
            return line
        }

        let notesGroup = NSStackView(views: [
            header("Notes"),
            row([NSTextField(labelWithString: "Notes folder"), folderField, chooseButton]),
        ])
        let editorGroup = NSStackView(views: [
            header("Editor"),
            row([NSTextField(labelWithString: "Font family"), fontPopup]),
            row([NSTextField(labelWithString: "Default size"), sizeSlider, sizeLabel]),
            row([NSTextField(labelWithString: "Scroll speed"), scrollSlider, scrollLabel]),
            wrapCheckbox,
            lineNumbersCheckbox,
            autoCompleteCheckbox,
            spellCheckbox,
        ])
        let appearanceGroup = NSStackView(views: [
            header("Appearance"),
            appearancePopup,
        ])

        let grid = NSStackView(views: [notesGroup, editorGroup, appearanceGroup])
        grid.orientation = .vertical
        grid.alignment = .leading
        grid.spacing = 14
        grid.translatesAutoresizingMaskIntoConstraints = false
        for group in [notesGroup, editorGroup, appearanceGroup] {
            group.orientation = .vertical
            group.alignment = .leading
            group.spacing = 6
        }
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -18),
            folderField.widthAnchor.constraint(equalToConstant: 250),
            sizeSlider.widthAnchor.constraint(equalToConstant: 180),
            scrollSlider.widthAnchor.constraint(equalToConstant: 180),
            fontPopup.widthAnchor.constraint(equalToConstant: 240),
        ])
        refreshFromPreferences()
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

    @objc private func scrollSpeedChanged() {
        let raw = scrollSlider.doubleValue
        // Snap to quarter steps so the slider is easy to land on a round value.
        let value = (raw * 4).rounded() / 4
        Preferences.shared.scrollSpeed = value
        scrollSlider.doubleValue = value
        scrollLabel.stringValue = formatSpeed(value)
    }

    private func formatSpeed(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return "\(text)×"
    }

    @objc private func fontChanged() {
        let index = fontPopup.indexOfSelectedItem
        if index == 0 {
            Preferences.shared.setFontSelection(family: "", monospaced: true)
        } else if index == 1 {
            Preferences.shared.setFontSelection(family: "", monospaced: false)
        } else if index - 2 < fontFamilies.count {
            Preferences.shared.setFontSelection(family: fontFamilies[index - 2], monospaced: false)
        }
    }

    @objc private func toggleWrap() {
        Preferences.shared.wordWrap = wrapCheckbox.state == .on
    }

    @objc private func toggleSpellCheck() {
        Preferences.shared.spellCheck = spellCheckbox.state == .on
    }

    @objc private func toggleLineNumbers() {
        Preferences.shared.showLineNumbers = lineNumbersCheckbox.state == .on
    }

    @objc private func toggleAutoComplete() {
        Preferences.shared.autoComplete = autoCompleteCheckbox.state == .on
    }

    @objc private func appearanceChanged() {
        let values = ["light", "dark", "system"]
        Preferences.shared.appearance = Preferences.Appearance(rawValue: values[appearancePopup.indexOfSelectedItem]) ?? .system
        // Let the popup menu finish closing before changing window appearance.
        DispatchQueue.main.async {
            AppDelegate.applyAppearance()
        }
    }
}
