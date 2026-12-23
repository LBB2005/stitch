import XCTest
@testable import Stitch

/// A comparison reads the other PDF as its tab showed it. When that tab's pages are then edited or rearranged,
/// the answer says so, and its "(other p. N)" links stop going to pages that may now be different ones.
final class AICompareStaleTests: XCTestCase {
    private let doc = NSObject()
    private let lease2 = URL(fileURLWithPath: "/tmp/Lease v2.pdf")

    private func compared() -> AIState {
        var state = AIState()
        state.start(.compare(lease2), pageCount: 3, document: doc)
        state.answer = "Rent went up (other p. 2)."
        state.phase = .done
        return state
    }

    func testEditingTheOtherPDFMakesTheComparisonStale() {
        var state = compared()
        XCTAssertFalse(state.otherStale)
        state.otherPDFChanged(URL(fileURLWithPath: "/tmp/./Lease v2.pdf"))
        XCTAssertTrue(state.otherStale)
        XCTAssertFalse(state.stale, "this PDF's pages haven't changed: its own links still work")
        XCTAssertEqual(state.linkedPageCount, 3)
    }

    func testAnotherPDFChangingDoesNothing() {
        var state = compared()
        state.otherPDFChanged(URL(fileURLWithPath: "/tmp/Invoice.pdf"))
        XCTAssertFalse(state.otherStale)
    }

    func testAnAnswerThatIsNotAComparisonIsNeverOtherStale() {
        var state = AIState()
        state.start(.summarize, pageCount: 3, document: doc)
        state.phase = .done
        state.otherPDFChanged(lease2)
        XCTAssertFalse(state.otherStale)
    }

    func testANewAskOrAFollowUpReadsTheOtherPDFAgain() {
        var state = compared()
        state.otherPDFChanged(lease2)
        state.start(.followUp("And the deposit?", asked: "Compared", answer: "Rent went up."), pageCount: 3, document: doc)
        XCTAssertFalse(state.otherStale, "a follow-up sends the other PDF as it is now")
        state.otherPDFChanged(lease2)
        state.start(.compare(lease2), pageCount: 3, document: doc)
        XCTAssertFalse(state.otherStale)
    }
}
