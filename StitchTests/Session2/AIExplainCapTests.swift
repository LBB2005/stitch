import XCTest
@testable import Stitch

/// Explain sends at most 4,000 characters of the selection, cut between words, and says when it cut.
final class AIExplainCapTests: XCTestCase {
    func testAShortSelectionGoesWhole() {
        let (passage, cut) = AIAnalysis.explainPassage("The tenant pays rent monthly.")
        XCTAssertEqual(passage, "The tenant pays rent monthly.")
        XCTAssertFalse(cut)
    }

    func testALongSelectionIsCutBetweenWords() {
        let text = String(repeating: "indemnification ", count: 400)   // 6,400 characters
        let (passage, cut) = AIAnalysis.explainPassage(text)
        XCTAssertTrue(cut)
        XCTAssertLessThanOrEqual(passage.count, 4_000)
        XCTAssertTrue(passage.hasSuffix("indemnification"), "cut mid-word: …\(passage.suffix(20))")
    }

    func testOneHugeWordStillFits() {
        let (passage, cut) = AIAnalysis.explainPassage(String(repeating: "x", count: 5_000))
        XCTAssertTrue(cut)
        XCTAssertEqual(passage.count, 4_000)
    }
}
