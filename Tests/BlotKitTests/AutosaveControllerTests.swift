import Foundation
import Testing
@testable import BlotKit

final class AutosaveControllerTests {
    @MainActor
    @Test func MarkDirtyWritesAfterDebounce() async {
        var count = 0
        let controller = AutosaveController(debounce: 0.05, periodic: 100) { count += 1; return true }
        controller.markDirty()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(count == 1)
        #expect(controller.isDirty == false)
    }

    @MainActor
    @Test func RapidEditsProduceOneWrite() async {
        var count = 0
        let controller = AutosaveController(debounce: 0.1, periodic: 100) { count += 1; return true }
        for _ in 0..<10 {
            controller.markDirty()
            try? await Task.sleep(for: .milliseconds(5))
        }
        try? await Task.sleep(for: .milliseconds(300))
        #expect(count == 1)
    }

    @MainActor
    @Test func FlushSavesImmediatelyAndClearsDirty() {
        var count = 0
        let controller = AutosaveController(debounce: 100, periodic: 100) { count += 1; return true }
        controller.markDirty()
        controller.flush()
        #expect(count == 1)
        #expect(controller.isDirty == false)
    }

    @MainActor
    @Test func FlushWithoutDirtyDoesNotWrite() {
        var count = 0
        let controller = AutosaveController(debounce: 100, periodic: 100) { count += 1; return true }
        controller.flush()
        #expect(count == 0)
    }

    @MainActor
    @Test func StopPreventsPendingWrite() async {
        var count = 0
        let controller = AutosaveController(debounce: 0.05, periodic: 100) { count += 1; return true }
        controller.markDirty()
        controller.stop()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(count == 0)
    }

    @MainActor
    @Test func WriteWaitsForTheDebounceInterval() async {
        var count = 0
        let controller = AutosaveController(debounce: 0.4, periodic: 100) { count += 1; return true }
        controller.markDirty()

        try? await Task.sleep(for: .milliseconds(150))
        #expect(count == 0)

        try? await Task.sleep(for: .milliseconds(500))
        #expect(count == 1)
    }

    @MainActor
    @Test func PeriodicTimerWritesWithoutFurtherEdits() async {
        var count = 0
        let controller = AutosaveController(debounce: 100, periodic: 0.1) { count += 1; return true }
        controller.markDirty()

        // Wait for the periodic timer rather than a fixed slice: the whole
        // suite shares one main run loop, so under load the timer can be
        // delayed past a tight deadline.
        let deadline = Date().addingTimeInterval(2)
        while count == 0, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        #expect(count >= 1)
        #expect(controller.isDirty == false)
    }

    @MainActor
    @Test func FlushReportsFailure() {
        let controller = AutosaveController(debounce: 100, periodic: 100) { false }
        controller.markDirty()
        #expect(controller.flush() == false)
        #expect(controller.isDirty)
    }

    @MainActor
    @Test func FailedSaveStaysDirtyAndIsRetried() async {
        var attempts = 0
        let controller = AutosaveController(debounce: 0.05, periodic: 0.1) {
            attempts += 1
            return false
        }
        controller.markDirty()

        // Wait for at least two attempts rather than asserting after one
        // fixed sleep: the main run loop is shared with the rest of the suite.
        let deadline = Date().addingTimeInterval(2)
        while attempts < 2, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        #expect(attempts >= 2)          // retried by the periodic timer
        #expect(controller.isDirty)
    }
}
