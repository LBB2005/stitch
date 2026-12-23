import XCTest
@testable import Stitch

/// An answer still coming when a white box was added isn't kept when it lands: it was asked without the box, so
/// it may quote what's now covered (follows the second review's finding 5).
final class AICoverWhileAskingTests: XCTestCase {
    private let doc = NSObject()

    func testAnAnswerStillComingWhenTextWasCoveredIsNotKept() {
        var state = AIState()
        state.start(.summarize, pageCount: 3, document: doc)
        state.phase = .running
        state.coversChanged()
        state.answer = "Answer to Summary"
        state.phase = .done
        state.keep(document: doc)
        state.start(.keyDates, pageCount: 3, document: doc)
        state.answer = "Answer to Key dates"
        state.phase = .done
        state.keep(document: doc)
        XCTAssertEqual(state.earlier(in: doc, model: "").map(\.request), [], "Summary was kept")
        XCTAssertFalse(state.reuse(.summarize, document: doc))
        XCTAssertTrue(state.reuse(.keyDates, document: doc), "an answer asked after the box is kept as usual")
    }
}
