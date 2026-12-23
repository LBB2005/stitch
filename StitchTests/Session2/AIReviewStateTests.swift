import XCTest
@testable import Stitch

/// Fixes from the review of Ask AI's panel state (findings 2 to 5).
final class AIReviewStateTests: XCTestCase {
    private let document = NSObject(), rearranged = NSObject()

    /// 2: "Ask about the rest" names pages as they were numbered when asked; after a rearrange they'd be others.
    func testNoPagesLeftOutAreOfferedOnceTheAnswerIsStale() {
        var state = AIState()
        state.start(.summarize, pageCount: 10, document: document)
        state.sent = AIAnalysis.Prepared(prompt: "", sentPages: [1], emptyPages: [], cutPages: [2, 3], characters: 100)
        state.answer = "A lease (p. 1)."
        state.phase = .done
        XCTAssertEqual(state.leftOut, [2, 3])
        state.viewerShows(rearranged)
        XCTAssertNil(state.leftOut)
    }

    /// 3: once Claude Code is found again, a kept answer shows instead of the "isn't installed" note.
    func testShowingAKeptAnswerClearsTheNotInstalledNote() {
        var state = AIState()
        state.start(.summarize, pageCount: 3, document: document)
        state.answer = "Kept."
        state.phase = .done
        state.keep(document: document)
        state.start(.keyDates, pageCount: 3, document: document)
        state.cliMissing = true
        XCTAssertTrue(state.reuse(.summarize, document: document))
        XCTAssertFalse(state.cliMissing)
    }

    /// 4: clicking the request that's running, with other pages chosen since, asks about those pages.
    func testTheRunningRequestWithOtherPagesIsANewAsk() {
        var state = AIState()
        state.start(.summarize, pageCount: 10, document: document)
        XCTAssertTrue(state.isAsking(.summarize))
        state.choosePages([5, 6], of: document, pageCount: 10)
        XCTAssertFalse(state.isAsking(.summarize), "the run is about every page, not pages 5 and 6")
        XCTAssertFalse(state.isAsking(.keyDates))
        state.choosePages(nil, of: document, pageCount: 10)
        XCTAssertTrue(state.isAsking(.summarize))
    }

    /// 5: the chosen pages are dropped when the document they were chosen in is gone (freed after a swap).
    func testChosenPagesGoWhenTheirDocumentIsGone() {
        var state = AIState()
        do {
            let gone = NSObject()
            state.choosePages([2, 3], of: gone, pageCount: 5)
        }
        XCTAssertEqual(state.scope, [2, 3])
        state.viewerShows(rearranged)
        XCTAssertNil(state.scope)
    }
}
