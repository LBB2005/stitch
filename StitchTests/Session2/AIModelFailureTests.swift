import XCTest
@testable import Stitch

/// A model chosen in Settings that the person's Claude account can't use: Claude Code points at its own /model
/// command, which means nothing in Stitch; the panel points at Stitch's Settings instead.
final class AIModelFailureTests: XCTestCase {
    func testClaudeCodesModelMessagePointsToSettings() {
        let said = AIAnalysis.plainFailure("There's an issue with the selected model (opus). It may not exist or you may not have access to it. Run /model to pick a different model.")
        XCTAssertTrue(said.contains("Settings"), said)
        XCTAssertTrue(said.contains("Ask AI model"), said)
        XCTAssertFalse(said.contains("/model"), said)
    }

    func testTheAPIsNotFoundModelSaysTheSame() {
        let said = AIAnalysis.plainFailure(#"API Error: 404 {"type":"error","error":{"type":"not_found_error","message":"model: claude-nope"}}"#)
        XCTAssertTrue(said.contains("Ask AI model"), said)
    }

    func testOtherNotFoundsAreLeftAlone() {
        let said = AIAnalysis.plainFailure("File not found: notes.txt")
        XCTAssertFalse(said.contains("Ask AI model"), said)
    }
}
