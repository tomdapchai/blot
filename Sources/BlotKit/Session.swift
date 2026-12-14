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
        if let override = ProcessInfo.processInfo.environment["BLOT_SUPPORT_DIR"] {
            self.defaults = UserDefaults(suiteName: "blot.uicheck.\(override.hashValue)") ?? defaults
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
