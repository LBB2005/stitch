import XCTest
@testable import Stitch

/// ⌘K dropped recent files and actions whose names have accents unless they were typed too:
/// "resume" didn't find "Résumé.pdf". Matching now ignores accents (and case), ranked as before.
final class CommandMatchAccentTests: XCTestCase {
    func testTypingWithoutAccentsFindsANameWithThem() {
        XCTAssertNotNil(CommandMatch.score("resume", "Résumé.pdf"))
        XCTAssertNotNil(CommandMatch.score("cafe menu", "Café Menu 2026.pdf"))
    }

    func testTypingWithAccentsFindsANameWithout() {
        XCTAssertNotNil(CommandMatch.score("résumé", "Resume final.pdf"))
    }

    func testRankingStillPrefersTheStartOfTheName() throws {
        let start = try XCTUnwrap(CommandMatch.score("resume", "Résumé.pdf"))
        let inside = try XCTUnwrap(CommandMatch.score("resume", "My résumé.pdf"))
        XCTAssertGreaterThan(start, inside)
    }

    func testANameWrittenWithCombiningAccentsMatches() {
        // Finder can store "é" as "e" plus a combining accent.
        XCTAssertNotNil(CommandMatch.score("résumé", "Re\u{301}sume\u{301}.pdf"))
    }

    func testUnrelatedWordsStillDontMatch() {
        XCTAssertNil(CommandMatch.score("lease", "Résumé.pdf"))
    }
}
