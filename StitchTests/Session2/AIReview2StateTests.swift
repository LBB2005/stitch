import XCTest
@testable import Stitch

/// Fixes from the second review of Ask AI's panel state.
final class AIReview2StateTests: XCTestCase {
    private let doc = NSObject()
    private let lease2 = URL(fileURLWithPath: "/tmp/Lease v2.pdf")

    private func answer(_ state: inout AIState, _ request: AIAnalysis.Request) {
        state.start(request, pageCount: 3, document: doc)
        state.answer = "Answer to \(request.title)"
        state.phase = .done
        state.keep(document: doc)
    }

    /// 2: a comparison, or a follow-up on one, is never kept: the other PDF can change, or another be compared.
    func testFollowUpsOnAComparisonAreNeverKept() {
        var state = AIState()
        answer(&state, .compare(lease2))
        let followUp = AIAnalysis.Request.followUp("And the rent?", asked: "Compared", answer: "Answer")
        answer(&state, followUp)
        answer(&state, .summarize)
        XCTAssertEqual(state.earlier(in: doc, model: "").map(\.request), [])
        XCTAssertFalse(state.reuse(followUp, document: doc))
    }

    /// 2: a kept follow-up on a summary comes back without the comparison asked since.
    func testAKeptFollowUpComesBackWithoutAComparison() {
        var state = AIState()
        answer(&state, .summarize)
        let followUp = AIAnalysis.Request.followUp("When?", asked: "Summary", answer: "Answer to Summary")
        answer(&state, followUp)
        answer(&state, .compare(lease2))
        XCTAssertTrue(state.reuse(followUp, document: doc))
        XCTAssertNil(state.comparedWith)
    }

    /// 3: the other PDF is matched through symlinks (/tmp is /private/tmp).
    func testTheOtherPDFIsMatchedThroughSymlinks() {
        var state = AIState()
        answer(&state, .compare(lease2))
        state.otherPDFChanged(URL(fileURLWithPath: "/private/tmp/Lease v2.pdf"))
        XCTAssertTrue(state.otherStale)
    }

    /// 4: renaming the other PDF's file keeps the comparison watching it.
    func testRenamingTheOtherPDFKeepsTheComparisonWatchingIt() {
        var state = AIState()
        answer(&state, .compare(lease2))
        let renamed = URL(fileURLWithPath: "/tmp/Lease 2027.pdf")
        state.otherPDFMoved(from: lease2, to: renamed)
        XCTAssertEqual(state.comparedWith, renamed)
        state.otherPDFChanged(renamed)
        XCTAssertTrue(state.otherStale)
    }

    /// 5: after text is covered, answers from before (which may quote it) aren't kept or sent back as a follow-up.
    func testCoveringTextDropsKeptAnswersAndFollowUps() {
        var state = AIState()
        answer(&state, .summarize)
        answer(&state, .keyDates)
        state.coversChanged()
        XCTAssertEqual(state.earlier(in: doc, model: "").map(\.request), [])
        XCTAssertFalse(state.reuse(.summarize, document: doc))
        XCTAssertEqual(state.request(forQuestion: "When is it due?"), .ask("When is it due?"))
    }
}
