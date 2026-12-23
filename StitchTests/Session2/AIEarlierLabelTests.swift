import XCTest
@testable import Stitch

/// How earlier answers read in the Earlier menu: explained passages are told apart by their first words.
final class AIEarlierLabelTests: XCTestCase {
    func testAnExplainedPassageShowsItsFirstWords() {
        let item = AIState.Earlier(request: .explain("The Tenant shall   indemnify\nthe Landlord against all claims"), scope: nil)
        XCTAssertEqual(AIPanel.earlierLabel(item), "Plain English: “The Tenant shall indemnify the Landlord…”")
    }

    func testAShortPassageIsShownWhole() {
        XCTAssertEqual(AIPanel.earlierLabel(AIState.Earlier(request: .explain("Late fees"), scope: nil)),
                       "Plain English: “Late fees”")
    }

    func testChosenPagesAndLongQuestions() {
        XCTAssertEqual(AIPanel.earlierLabel(AIState.Earlier(request: .summarize, scope: [2, 3])), "Summary · pages 2, 3")
        let long = String(repeating: "when is the rent due ", count: 5)
        XCTAssertLessThanOrEqual(AIPanel.earlierLabel(AIState.Earlier(request: .ask(long), scope: nil)).count, 60)
    }
}
