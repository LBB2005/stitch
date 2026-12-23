import XCTest
@testable import Stitch

/// Explain with nothing to send says why: nothing selected, or everything selected is under a white box.
final class AIExplainCoveredTests: XCTestCase {
    func testNothingSelected() {
        XCTAssertEqual(AIAnalysis.explainRefusal(selected: "", sendable: ""),
                       "Select some text in the PDF first, then click Explain")
    }

    func testAllUnderAWhiteBox() {
        let said = AIAnalysis.explainRefusal(selected: "Account 4417", sendable: "  ")
        XCTAssertEqual(said, "The selected text is under a white box, so Ask AI won't send it")
    }

    func testSomethingToSend() {
        XCTAssertNil(AIAnalysis.explainRefusal(selected: "Late payments", sendable: "Late payments"))
    }
}
