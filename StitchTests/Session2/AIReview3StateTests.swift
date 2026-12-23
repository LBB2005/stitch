import XCTest
@testable import Stitch

/// Fixes from the third review of Ask AI's panel state.
final class AIReview3StateTests: XCTestCase {
    private let doc = NSObject()
    private let lease2 = URL(fileURLWithPath: "/tmp/Lease v2.pdf")

    private func answer(_ state: inout AIState, _ request: AIAnalysis.Request) {
        state.start(request, pageCount: 3, document: doc)
        state.answer = "Answer to \(request.title)"
        state.phase = .done
        state.keep(document: doc)
    }

    /// 1: What to do depends on what's filled in and signed since, which the text doesn't show: never kept.
    func testWhatToDoIsNeverKept() {
        var state = AIState()
        answer(&state, .toDo)
        answer(&state, .summarize)
        XCTAssertFalse(state.reuse(.toDo, document: doc))
        XCTAssertEqual(state.earlier(in: doc, model: "").map(\.request), [])
        XCTAssertTrue(state.reuse(.summarize, document: doc), "other answers are kept as before")
    }

    /// 3: a white box added in the other PDF's tab: the comparison shown isn't sent back with a follow-up.
    func testCoveringTextInTheOtherPDFStopsFollowUpsOnTheComparison() {
        var state = AIState()
        answer(&state, .compare(lease2))
        state.otherCoversChanged(URL(fileURLWithPath: "/private/tmp/Lease v2.pdf"))
        XCTAssertEqual(state.request(forQuestion: "And the salary?"), .ask("And the salary?"))
    }

    /// 3: a white box in some other tab changes nothing here.
    func testCoveringTextInAnUnrelatedTabChangesNothing() {
        var state = AIState()
        answer(&state, .compare(lease2))
        state.otherCoversChanged(URL(fileURLWithPath: "/tmp/Unrelated.pdf"))
        if case .followUp = state.request(forQuestion: "And the rent?") {} else { XCTFail("follow-up expected") }
    }
}
