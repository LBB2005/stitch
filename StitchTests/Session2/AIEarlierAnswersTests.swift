import XCTest
@testable import Stitch

/// Earlier answers about this PDF, newest first, to go back to without asking again: never the one shown, never
/// one about another document or asked of another model.
final class AIEarlierAnswersTests: XCTestCase {
    private let doc = NSObject(), other = NSObject()

    private func answer(_ state: inout AIState, _ request: AIAnalysis.Request, model: String = "", in document: AnyObject? = nil) {
        state.start(request, pageCount: 3, document: document ?? doc, model: model)
        state.answer = "Answer to \(request.title)"
        state.phase = .done
        state.keep(document: document ?? doc)
    }

    func testListsEarlierAnswersNewestFirstLeavingOutTheOneShown() {
        var state = AIState()
        answer(&state, .summarize)
        answer(&state, .keyDates)
        answer(&state, .ask("Who pays for repairs?"))
        XCTAssertEqual(state.earlier(in: doc, model: "").map(\.request), [.keyDates, .summarize])
    }

    func testWhileAnAnswerIsBeingWrittenAllAreListed() {
        var state = AIState()
        answer(&state, .summarize)
        answer(&state, .keyDates)
        state.start(.risks, pageCount: 3, document: doc)
        XCTAssertEqual(state.earlier(in: doc, model: "").map(\.request), [.keyDates, .summarize])
    }

    func testAskingAgainMovesItToTheTop() {
        var state = AIState()
        answer(&state, .summarize)
        answer(&state, .keyDates)
        answer(&state, .summarize)
        answer(&state, .risks)
        XCTAssertEqual(state.earlier(in: doc, model: "").map(\.request), [.summarize, .keyDates])
    }

    func testOnlyThisDocumentAndThisModel() {
        var state = AIState()
        answer(&state, .summarize, model: "opus")
        answer(&state, .keyDates)
        answer(&state, .risks)
        XCTAssertEqual(state.earlier(in: doc, model: "").map(\.request), [.keyDates])
        XCTAssertEqual(state.earlier(in: other, model: "").map(\.request), [])
    }

    func testChosenPagesAreKeptWithTheAnswer() {
        var state = AIState()
        state.choosePages([2], of: doc, pageCount: 3)
        answer(&state, .summarize)
        state.choosePages(nil, of: doc, pageCount: 3)
        answer(&state, .summarize)
        let earlier = state.earlier(in: doc, model: "")
        XCTAssertEqual(earlier.count, 1)
        XCTAssertEqual(earlier.first?.scope, [2])
    }

    func testShowingOneShowsItsAnswerAndItsPages() {
        var state = AIState()
        state.choosePages([2], of: doc, pageCount: 3)
        answer(&state, .summarize)
        state.choosePages(nil, of: doc, pageCount: 3)
        answer(&state, .keyDates)
        guard let first = state.earlier(in: doc, model: "").first else { return XCTFail("nothing earlier") }
        XCTAssertTrue(state.showEarlier(first, document: doc, model: "", pageCount: 3))
        XCTAssertEqual(state.request, .summarize)
        XCTAssertEqual(state.answer, "Answer to Summary")
        XCTAssertEqual(state.scope, [2])
        XCTAssertTrue(state.fromEarlier)
        XCTAssertEqual(state.earlier(in: doc, model: "").map(\.request), [.keyDates])
    }
}
