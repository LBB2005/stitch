import XCTest
@testable import Stitch

/// A PDF too long to send whole: the answer offers to ask the same about the pages left out, which works through
/// the page scope. The page that crossed the limit is asked about again unless it was the first page sent, which
/// alone was over the limit (asking about it again would cut it again).
final class AILeftOutTests: XCTestCase {
    private let document = NSObject()

    private func done(_ request: AIAnalysis.Request = .summarize, sent: [Int], cut: [Int]) -> AIState {
        var state = AIState()
        state.start(request, pageCount: 10, document: document)
        state.sent = AIAnalysis.Prepared(prompt: "", sentPages: sent, emptyPages: [], cutPages: cut, characters: 100)
        state.answer = "A lease (p. 1)."
        state.phase = .done
        return state
    }

    func testThePagesLeftOutAreOffered() {
        XCTAssertEqual(done(sent: [1, 2, 3], cut: [3, 4, 5]).leftOut, [3, 4, 5], "page 3 was cut short: ask it whole")
    }

    func testAFirstPageOverTheLimitIsntOfferedAgain() {
        XCTAssertEqual(done(sent: [1], cut: [1, 2]).leftOut, [2])
        XCTAssertNil(done(sent: [4], cut: [4]).leftOut, "nothing else was left out")
    }

    func testNothingLeftOutNothingOffered() {
        XCTAssertNil(done(sent: [1, 2], cut: []).leftOut)
    }

    func testOnlyForAFinishedAnswerAboutThisPDF() {
        var running = done(sent: [1], cut: [2])
        running.phase = .running
        XCTAssertNil(running.leftOut)
        XCTAssertNil(done(.compare(URL(fileURLWithPath: "/tmp/B.pdf")), sent: [1], cut: [2]).leftOut)
        XCTAssertNil(done(.followUp("And?", asked: "Q", answer: "A"), sent: [1], cut: [2]).leftOut)
        XCTAssertNil(done(.explain("a passage"), sent: [1], cut: [2]).leftOut)
        XCTAssertNil(done(.suggestName, sent: [1], cut: [2]).leftOut)
        XCTAssertEqual(done(.ask("When is rent due?"), sent: [1], cut: [2]).leftOut, [2])
    }
}
