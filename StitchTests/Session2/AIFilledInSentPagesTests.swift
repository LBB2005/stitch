import XCTest
@testable import Stitch

/// What to do's <filled_in> names only pages that were sent: not a page with no text, not pages past the send
/// limit (labels there are document text the reader is told wasn't sent).
final class AIFilledInSentPagesTests: XCTestCase {
    private func filledIn(_ prompt: String) -> String {
        guard let open = prompt.range(of: "<filled_in>"), let close = prompt.range(of: "</filled_in>") else { return "" }
        return String(prompt[open.upperBound..<close.lowerBound])
    }

    func testOnlyPagesSent() {
        let pages = [AIAnalysis.Page(number: 1, text: "Name: ____"),
                     AIAnalysis.Page(number: 2, text: ""),
                     AIAnalysis.Page(number: 3, text: String(repeating: "Terms and conditions. ", count: 400)),
                     AIAnalysis.Page(number: 4, text: "Employer: ____")]
        var done = AIAnalysis.Done()
        done.fields = [.init(label: "Name", page: 1), .init(label: "Scanned field", page: 2), .init(label: "Employer", page: 4)]
        done.ticked = [2, 4]
        done.signatures = [4]
        done.initials = [1]
        let sent = AIAnalysis.prepare(.toDo, title: "Form", pages: pages, budget: 2_000, done: done)
        XCTAssertFalse(sent.sentPages.contains(2))
        XCTAssertFalse(sent.sentPages.contains(4), "page 4 is past the limit")
        let list = filledIn(sent.prompt)
        XCTAssertTrue(list.contains("“Name” (p. 1)"), list)
        XCTAssertTrue(list.contains("initials (p. 1)"), list)
        for leaked in ["Scanned field", "Employer", "(p. 2)", "(p. 4)"] {
            XCTAssertFalse(list.contains(leaked), "\(leaked) is on a page that wasn't sent:\n\(list)")
        }
    }

    func testNothingLeftAfterThatSendsNothing() {
        let pages = [AIAnalysis.Page(number: 1, text: "Form"), AIAnalysis.Page(number: 2, text: "")]
        var done = AIAnalysis.Done()
        done.fields = [.init(label: "Scanned field", page: 2)]
        let sent = AIAnalysis.prepare(.toDo, title: "Form", pages: pages, done: done)
        XCTAssertFalse(sent.prompt.contains("<filled_in>"))
        XCTAssertFalse(sent.toldWhatsDone)
    }
}
