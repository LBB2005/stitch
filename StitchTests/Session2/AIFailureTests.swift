import XCTest
@testable import Stitch

/// What the panel says when Claude Code can't answer. The lines below are what `claude -p` really prints when it
/// isn't signed in (captured with an empty CLAUDE_CONFIG_DIR): a made-up "assistant" message carrying the error,
/// then an error result.
final class AIFailureTests: XCTestCase {
    private static let notSignedIn = [
        #"{"type":"assistant","error":"authentication_failed","is_api_error_message":true,"message":{"id":"x","model":"<synthetic>","role":"assistant","type":"message","content":[{"type":"text","text":"Not logged in · Please run /login"}]},"session_id":"s"}"#,
        #"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in · Please run /login","session_id":"s"}"#,
    ]

    func testAnErrorMessageIsNotShownAsTheAnswer() {
        var parser = AIAnalysis.StreamParser()
        let events = parser.feed(Data((Self.notSignedIn.joined(separator: "\n") + "\n").utf8))
        XCTAssertEqual(events, [.failed("Not logged in · Please run /login")])
    }

    func testFailuresAreSaidInPlainWords() {
        let signIn = AIAnalysis.plainFailure("Not logged in · Please run /login")
        XCTAssertTrue(signIn.contains("isn't signed in"), signIn)
        XCTAssertTrue(signIn.contains("Terminal"), signIn)
        XCTAssertFalse(signIn.contains("/login"), signIn)

        XCTAssertTrue(AIAnalysis.plainFailure("Invalid API key · Please run /login").contains("isn't signed in"))
        XCTAssertTrue(AIAnalysis.plainFailure("error: unknown option '--tools'").contains("claude update"))
        let limit = AIAnalysis.plainFailure("Claude AI usage limit reached|1798012800")
        XCTAssertTrue(limit.contains("usage limit"), limit)
        XCTAssertFalse(limit.contains("|1798012800"), limit)
        XCTAssertTrue(AIAnalysis.plainFailure("API Error: 529 Overloaded").contains("busy"))
        XCTAssertEqual(AIAnalysis.plainFailure("Something new went wrong"), "Something new went wrong",
                       "anything else is shown as Claude Code said it")
    }
}
