import AppKit
import NoteCore

public final class Preferences {
    public static let shared = Preferences()

    /// Posted after an editor preference changes so open tabs can apply it
    /// without being reopened.
    public static let didChangeNotification = Notification.Name("BlotPreferencesDidChange")

    private func changed() {
        NotificationCenter.default.post(name: Preferences.didChangeNotification, object: self)
    }

    /// Under `BLOT_SUPPORT_DIR` the whole preference set is the harness's own.
    /// Without this a capture run reads the user's notes folder — and would
    /// create and delete notes there — and could rewrite their preferences on
    /// top. The suite name matches `Session`'s, so one run is one isolated
    /// domain instead of two half-overridden ones.
    private let defaults: UserDefaults

    private init() {
        if let override = ProcessInfo.processInfo.environment["BLOT_SUPPORT_DIR"] {
            defaults = UserDefaults(suiteName: HarnessDefaults.suiteName(for: override))
                ?? .standard
        } else {
            defaults = .standard
        }
    }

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
        set { defaults.set(newValue, forKey: "monospacedFont"); changed() }
    }

    /// Chosen font family name, or empty for the System / System Monospaced
    /// defaults selected by `monospacedFont`.
    public var fontFamily: String {
        get { defaults.string(forKey: "fontFamily") ?? "" }
        set { defaults.set(newValue, forKey: "fontFamily"); changed() }
    }

    /// Sets the font picker's two backing values with a single change
    /// notification, so open tabs only relayout once per selection.
    public func setFontSelection(family: String, monospaced: Bool) {
        defaults.set(family, forKey: "fontFamily")
        defaults.set(monospaced, forKey: "monospacedFont")
        changed()
    }

    public var spellCheck: Bool {
        get { defaults.object(forKey: "spellCheck") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "spellCheck"); changed() }
    }

    public var wordWrap: Bool {
        get { defaults.object(forKey: "wordWrap") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "wordWrap"); changed() }
    }

    public var showLineNumbers: Bool {
        get { defaults.object(forKey: "showLineNumbers") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showLineNumbers"); changed() }
    }

    public var autoComplete: Bool {
        get { defaults.object(forKey: "autoComplete") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "autoComplete"); changed() }
    }

    /// Multiplier applied to scroll wheel and trackpad movement in the editor.
    /// 1.0 is the system pace; Blot starts a little faster because TextKit's
    /// default felt sluggish for long notes on high-density displays.
    public var scrollSpeed: Double {
        get {
            let value = defaults.double(forKey: "scrollSpeed")
            return value > 0 ? min(max(value, 0.25), 4.0) : 1.5
        }
        set { defaults.set(min(max(newValue, 0.25), 4.0), forKey: "scrollSpeed"); changed() }
    }

    public enum Appearance: String {
        /// Light by default: Blot follows the reference editor, whose light UI is
        /// the intended look. Dark and System stay available.
        case light, dark, system
    }

    public var appearance: Appearance {
        get { Appearance(rawValue: defaults.string(forKey: "appearance") ?? "light") ?? .light }
        set { defaults.set(newValue.rawValue, forKey: "appearance") }
    }
}
