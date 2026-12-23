import XCTest
@testable import Stitch

/// Claude Code's "prompt is too long" (a PDF past the model's window even after Stitch's own limit, or a long
/// follow-up) says what to do now that some pages can be chosen: pick them in the Pages panel.
final class AITooLongWordingTests: XCTestCase {
    func testTooLongPointsToChoosingPages() {
        let said = AIAnalysis.plainFailure("API Error: 400 prompt is too long: 212000 tokens > 200000 maximum")
        XCTAssertTrue(said.contains("too much text"), said)
        XCTAssertTrue(said.contains("Pages panel"), said)
        XCTAssertTrue(said.contains("Ask AI"), said)
    }
}
