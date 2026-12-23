import XCTest
@testable import Stitch

/// "What was sent" says everything What to do was told about what's done, ticked boxes included.
final class AIDescribeTickedTests: XCTestCase {
    func testWhatWasSentMentionsTickedBoxes() {
        var done = AIAnalysis.Done()
        done.ticked = [1]
        let sent = AIAnalysis.prepare(.toDo, title: "Form", pages: [AIAnalysis.Page(number: 1, text: "Form")], done: done)
        let said = AIAnswerText.describe(sent)
        XCTAssertTrue(said.contains("pages boxes are ticked"), said)
        XCTAssertTrue(said.contains("not what's in them"), said)
    }
}
