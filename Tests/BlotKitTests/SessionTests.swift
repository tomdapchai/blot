import Foundation
import Testing
@testable import BlotKit

final class SessionTests {
    private var defaults: UserDefaults!
    private var suiteName: String!

    init() {
        suiteName = "blot-session-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func LoadReturnsNilWhenNothingSaved() {
        let session = Session(defaults: defaults)
        #expect(session.load() == nil)
    }

    @Test func RoundTrip() {
        let state = SessionState(
            tabs: [
                TabState(path: "/a.note", caret: 4, selectionLength: 0, scrollX: 0, scrollY: 120, fontSize: 13),
                TabState(path: "/b.note", caret: 0, selectionLength: 2, scrollX: 0, scrollY: 0, fontSize: 18),
            ],
            selectedIndex: 1
        )
        let session = Session(defaults: defaults)
        session.save(state)
        #expect(session.load() == state)
    }

    @Test func ClearRemovesState() {
        let session = Session(defaults: defaults)
        session.save(SessionState(tabs: [], selectedIndex: 0))
        session.clear()
        #expect(session.load() == nil)
    }
}
