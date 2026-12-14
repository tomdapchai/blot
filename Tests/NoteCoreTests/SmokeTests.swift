import XCTest
@testable import NoteCore

final class SmokeTests: XCTestCase {
    func testVersionIsExposed() {
        XCTAssertEqual(noteCoreVersion, "0.1.0")
    }
}
