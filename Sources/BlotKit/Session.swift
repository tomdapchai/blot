import Foundation

/// The defaults domain a harness run is isolated into.
///
/// The name has to depend only on `BLOT_SUPPORT_DIR`: the same directory must
/// map to the same suite in every process, or a relaunch cannot see the session
/// the previous run saved. `String.hashValue` is seeded randomly per process and
/// must not be used for this.
enum HarnessDefaults {
    static func suiteName(for override: String) -> String {
        let sanitized = override.replacingOccurrences(
            of: "[^A-Za-z0-9]",
            with: "_",
            options: .regularExpression
        )
        return "blot.uicheck.\(sanitized)"
    }
}

public struct TabState: Codable, Equatable {
    public var path: String
    public var caret: Int
    public var selectionLength: Int
    public var scrollX: Double
    public var scrollY: Double
    public var fontSize: Double
    /// Optional so sessions written before explicit Save existed still decode.
    public var isUntitled: Bool?

    public init(
        path: String,
        caret: Int,
        selectionLength: Int,
        scrollX: Double,
        scrollY: Double,
        fontSize: Double,
        isUntitled: Bool? = nil
    ) {
        self.path = path
        self.caret = caret
        self.selectionLength = selectionLength
        self.scrollX = scrollX
        self.scrollY = scrollY
        self.fontSize = fontSize
        self.isUntitled = isUntitled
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
        if let override = ProcessInfo.processInfo.environment["BLOT_SUPPORT_DIR"] {
            self.defaults = UserDefaults(suiteName: HarnessDefaults.suiteName(for: override)) ?? defaults
        } else {
            self.defaults = defaults
        }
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
