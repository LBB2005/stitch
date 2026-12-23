import XCTest
@testable import Stitch

/// ⌘K can ask Claude about the open PDF, but only when what's typed says so: "ask when does it end" or
/// "ai what is this". A query that merely looks like a file name never sends the document anywhere.
final class CommandBarAskTests: XCTestCase {
    func testAQuestionNeedsAnAskWordFirst() {
        XCTAssertEqual(CommandBarModel.aiQuestion(in: "ask when does the lease end?"), "when does the lease end?")
        XCTAssertEqual(CommandBarModel.aiQuestion(in: "Ask: who signs?"), "who signs?")
        XCTAssertEqual(CommandBarModel.aiQuestion(in: "AI what is this"), "what is this")
        XCTAssertEqual(CommandBarModel.aiQuestion(in: "claude, summarize it"), "summarize it")
        XCTAssertEqual(CommandBarModel.aiQuestion(in: "  ask   how much is rent  "), "how much is rent")
    }

    func testOtherQueriesAreNotQuestions() {
        for query in ["", "ask", "ask   ", "lease", "key dates", "summarize", "askew drawings.pdf", "aim high",
                      "claudette.pdf", "tasks"] {
            XCTAssertNil(CommandBarModel.aiQuestion(in: query), query)
        }
    }
}
