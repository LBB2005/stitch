import XCTest
@testable import Stitch

/// Answers are kept per request while the viewer shows the same document, so asking again doesn't run Claude
/// again; a rearranged or edited document (a new one in the viewer) asks afresh.
final class AIKeptAnswerTests: XCTestCase {
    private let document = NSObject(), rebuilt = NSObject()

    private func answered(_ request: AIAnalysis.Request, _ answer: String) -> AIState {
        var state = AIState()
        state.request = request
        state.answer = answer
        state.pageCount = 3
        state.sent = AIAnalysis.Prepared(prompt: "p", sentPages: [1, 2, 3], emptyPages: [], cutPages: [], characters: 10)
        state.phase = .done
        state.keep(document: document)
        return state
    }

    func testAKeptAnswerIsShownAgainForTheSameDocument() {
        var state = answered(.summarize, "A lease (p. 1).")
        state.request = .keyDates
        state.answer = ""
        state.phase = .running
        state.phase = .done
        XCTAssertTrue(state.reuse(.summarize, document: document))
        XCTAssertEqual(state.request, .summarize)
        XCTAssertEqual(state.answer, "A lease (p. 1).")
        XCTAssertEqual(state.phase, .done)
        XCTAssertEqual(state.sent?.sentPages, [1, 2, 3])
        XCTAssertTrue(state.fromEarlier)
    }

    func testADifferentDocumentOrRequestAsksAfresh() {
        var state = answered(.summarize, "A lease (p. 1).")
        XCTAssertFalse(state.reuse(.summarize, document: rebuilt), "the pages changed")
        XCTAssertFalse(state.reuse(.keyDates, document: document))
        XCTAssertFalse(state.reuse(.ask("When does it end?"), document: document))
    }

    func testOnlyFinishedAnswersAreKept() {
        var state = AIState()
        state.request = .toDo
        state.answer = "Sign on"
        state.phase = .stopped
        state.keep(document: document)
        state.phase = .failed("x")
        state.keep(document: document)
        XCTAssertFalse(state.reuse(.toDo, document: document))
    }

    func testARunStartedFreshIsNotMarkedEarlier() {
        var state = answered(.summarize, "One")
        XCTAssertTrue(state.reuse(.summarize, document: document))
        state.start(.summarize, pageCount: 3)
        XCTAssertFalse(state.fromEarlier)
        XCTAssertEqual(state.answer, "")
        XCTAssertEqual(state.phase, .running)
        state.answer = "Two"
        state.phase = .done
        state.keep(document: document)
        XCTAssertTrue(state.reuse(.summarize, document: document))
        XCTAssertEqual(state.answer, "Two", "the newer answer replaces the kept one")
    }
}

extension AIKeptAnswerTests {
    /// A document that's gone can't match a new one that happens to get its address.
    func testAKeptAnswerForAFreedDocumentIsNotReused() {
        var state = AIState()
        autoreleasepool {
            let gone = NSObject()
            state.request = .summarize
            state.answer = "Old pages"
            state.phase = .done
            state.keep(document: gone)
        }
        let fresh = NSObject()
        XCTAssertFalse(state.reuse(.summarize, document: fresh))
    }
}
