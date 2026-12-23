import XCTest
@testable import Stitch

/// A kept answer is the answer of the model that gave it: after choosing another model in Settings, asking the
/// same thing runs it again instead of showing the other model's answer.
final class AIKeptModelTests: XCTestCase {
    private let document = NSObject()

    private func answered(by model: String) -> AIState {
        var state = AIState()
        state.start(.summarize, pageCount: 2, document: document, model: model)
        state.answer = "A lease (p. 1)."
        state.phase = .done
        state.keep(document: document)
        return state
    }

    func testAnotherModelAsksAfresh() {
        var state = answered(by: "opus")
        XCTAssertFalse(state.reuse(.summarize, document: document, model: "haiku"))
        XCTAssertFalse(state.reuse(.summarize, document: document, model: ""), "Claude Code's default isn't Opus")
    }

    func testTheSameModelShowsTheKeptAnswer() {
        var state = answered(by: "opus")
        XCTAssertTrue(state.reuse(.summarize, document: document, model: "opus"))
        XCTAssertEqual(state.answer, "A lease (p. 1).")
    }

    func testTheModelIsTheOneAskedNotTheSettingWhenItFinished() {
        // start records the model; changing the setting while it runs doesn't relabel the answer.
        var state = answered(by: "")
        XCTAssertTrue(state.reuse(.summarize, document: document, model: ""))
        XCTAssertFalse(state.reuse(.summarize, document: document, model: "sonnet"))
    }
}
