import XCTest
@testable import Stitch

/// L17: History read a change inside a word as adding or removing the whole word: "48 hours" → "48 hour"
/// said Removed “hours”.
final class HistoryWordingTests: XCTestCase {
    func testAChangeInsideAWordQuotesTheWordOnBothSides() {
        XCTAssertEqual(HistoryLog.changeSummary(from: "48 hours", to: "48 hour"), "Changed “hours” to “hour”")
        XCTAssertEqual(HistoryLog.changeSummary(from: "the color red", to: "the colour red"), "Changed “color” to “colour”")
        XCTAssertEqual(HistoryLog.changeSummary(from: "Unit", to: "Units"), "Changed “Unit” to “Units”")
    }

    func testWholeWordsAreStillAddedAndRemoved() {
        XCTAssertEqual(HistoryLog.changeSummary(from: "a b", to: "a x b"), "Added “x”")
        XCTAssertEqual(HistoryLog.changeSummary(from: "a x b", to: "a b"), "Removed “x”")
        XCTAssertEqual(HistoryLog.changeSummary(from: "Unit", to: "Unit 4B"), "Added “4B”")
        XCTAssertEqual(HistoryLog.changeSummary(from: "give 24 hours' notice", to: "give 48 hours' notice"),
                       "Changed “24” to “48”")
    }
}
