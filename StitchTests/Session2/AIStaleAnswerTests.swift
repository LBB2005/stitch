import XCTest
@testable import Stitch

/// After the pages are rearranged or edited, an answer shown about the old pages says so, and its "(p. N)"
/// links stop jumping to pages that may now be different ones.
final class AIStaleAnswerTests: XCTestCase {
    private let before = NSObject(), after = NSObject()

    func testAnAnswerAboutOtherPagesIsStale() {
        var state = AIState()
        state.start(.summarize, pageCount: 3, document: before)
        state.answer = "A lease (p. 2)."
        state.phase = .done
        state.viewerShows(before)
        XCTAssertFalse(state.stale)
        XCTAssertEqual(state.linkedPageCount, 3)

        state.viewerShows(after)
        XCTAssertTrue(state.stale)
        XCTAssertEqual(state.linkedPageCount, 0, "no page links: page 2 may be another page now")
    }

    func testChangesWhileWritingMakeTheAnswerStaleToo() {
        var state = AIState()
        state.start(.keyDates, pageCount: 3, document: before)
        state.viewerShows(after)
        state.answer = "Due 1 March (p. 1)."
        state.phase = .done
        XCTAssertTrue(state.stale)
    }

    func testANewAnswerIsNotStale() {
        var state = AIState()
        state.start(.summarize, pageCount: 3, document: before)
        state.answer = "Old."
        state.phase = .done
        state.viewerShows(after)
        state.start(.summarize, pageCount: 4, document: after)
        XCTAssertFalse(state.stale)
        state.answer = "New."
        state.phase = .done
        state.keep(document: after)
        state.start(.toDo, pageCount: 4, document: after)
        XCTAssertTrue(state.reuse(.summarize, document: after))
        XCTAssertFalse(state.stale)
    }

    func testNothingShownIsNeverStale() {
        var state = AIState()
        state.viewerShows(after)
        XCTAssertFalse(state.stale)
    }
}
