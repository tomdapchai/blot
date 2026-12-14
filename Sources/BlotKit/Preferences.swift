import AppKit
import NoteCore

public final class Preferences {
    public static let shared = Preferences()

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
        /// Light by default: Blot follows the reference editor, whose light UI is
        /// the intended look. Dark and System stay available.
        case light, dark, system
    }

    public var appearance: Appearance {
        get { Appearance(rawValue: defaults.string(forKey: "appearance") ?? "light") ?? .light }
        set { defaults.set(newValue.rawValue, forKey: "appearance") }
    }
}
