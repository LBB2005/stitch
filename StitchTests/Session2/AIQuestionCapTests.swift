import XCTest
@testable import Stitch

/// A question sent to Ask AI is at most 4,000 characters, cut between words, and says when it was cut.
final class AIQuestionCapTests: XCTestCase {
    func testAShortQuestionGoesWhole() {
        let (question, cut) = AIAnalysis.cappedQuestion("When does the lease end?")
        XCTAssertEqual(question, "When does the lease end?")
        XCTAssertFalse(cut)
    }

    func testAHugePasteIsCutBetweenWords() {
        let (question, cut) = AIAnalysis.cappedQuestion(String(repeating: "termination ", count: 1_000))
        XCTAssertTrue(cut)
        XCTAssertLessThanOrEqual(question.count, AIAnalysis.questionLimit)
        XCTAssertTrue(question.hasSuffix("termination"), "…\(question.suffix(20))")
    }
}
