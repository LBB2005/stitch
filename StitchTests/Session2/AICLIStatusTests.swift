import XCTest
@testable import Stitch

/// Settings says whether Ask AI can find Claude Code, and where (a file check; nothing is run).
final class AICLIStatusTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/someone")

    func testFoundUnderHomeIsShownWithATilde() {
        let said = AIAnalysis.cliStatus(URL(fileURLWithPath: "/Users/someone/.local/bin/claude"), home: home)
        XCTAssertEqual(said, "Uses Claude Code at ~/.local/bin/claude.")
    }

    func testFoundElsewhereIsShownWhole() {
        XCTAssertEqual(AIAnalysis.cliStatus(URL(fileURLWithPath: "/opt/homebrew/bin/claude"), home: home),
                       "Uses Claude Code at /opt/homebrew/bin/claude.")
    }

    func testNotFoundSaysHowToGetIt() {
        let said = AIAnalysis.cliStatus(nil, home: home)
        XCTAssertTrue(said.contains("isn't installed"), said)
        XCTAssertTrue(said.contains("claude.com/code"), said)
    }

    func testAHomeLookalikeIsntShortened() {
        XCTAssertEqual(AIAnalysis.cliStatus(URL(fileURLWithPath: "/Users/someone2/bin/claude"), home: home),
                       "Uses Claude Code at /Users/someone2/bin/claude.")
    }
}
