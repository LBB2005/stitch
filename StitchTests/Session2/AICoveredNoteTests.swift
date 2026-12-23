import XCTest
@testable import Stitch

/// "What was sent" says when text under white boxes was left out, so the person can see it wasn't sent.
final class AICoveredNoteTests: XCTestCase {
    private func sent(covered: [Int]) -> AIAnalysis.Prepared {
        var prepared = AIAnalysis.Prepared(prompt: "", sentPages: [1, 2, 3], emptyPages: [], cutPages: [], characters: 900)
        prepared.coveredPages = covered
        return prepared
    }

    func testCoveredPagesAreNamed() {
        let one = AIAnswerText.describe(sent(covered: [1]))
        XCTAssertTrue(one.contains("white box") && one.contains("page 1"), one)
        let two = AIAnswerText.describe(sent(covered: [1, 3]))
        XCTAssertTrue(two.contains("pages 1 and 3") || two.contains("pages 1, 3"), two)
    }

    func testNothingSaidWithoutWhiteBoxes() {
        XCTAssertFalse(AIAnswerText.describe(sent(covered: [])).contains("white box"))
    }
}
