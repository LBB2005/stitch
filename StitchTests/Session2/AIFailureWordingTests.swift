import XCTest
@testable import Stitch

/// More of what Claude Code says when it can't answer, in plain words: its newer limit wording, no internet,
/// and a document too long for one ask.
final class AIFailureWordingTests: XCTestCase {
    func testTheNewerLimitWordingIsALimit() {
        let said = AIAnalysis.plainFailure("5-hour limit reached ∙ resets 3pm")
        XCTAssertTrue(said.contains("usage limit"), said)
        XCTAssertTrue(said.contains("resets 3pm"), "when it resets is kept: \(said)")
        XCTAssertTrue(AIAnalysis.plainFailure("Weekly limit reached ∙ resets Mon 9am").contains("usage limit"))
    }

    func testNoInternetIsSaidPlainly() {
        for message in ["API Error: Connection error.", "fetch failed", "getaddrinfo ENOTFOUND api.anthropic.com",
                        "Request timed out.", "connect ECONNREFUSED 127.0.0.1:443"] {
            let said = AIAnalysis.plainFailure(message)
            XCTAssertTrue(said.contains("couldn't reach Anthropic"), "\(message) → \(said)")
        }
    }

    func testTooMuchTextIsSaidPlainly() {
        let said = AIAnalysis.plainFailure("Prompt is too long")
        XCTAssertTrue(said.contains("too much text"), said)
    }
}
