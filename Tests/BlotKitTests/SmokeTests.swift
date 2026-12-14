import XCTest
@testable import BlotKit

final class BlotKitSmokeTests: XCTestCase {
    func testEditorFontSizeIsThirteen() {
        XCTAssertEqual(Theme.editorFontSize, 13)
    }
}
