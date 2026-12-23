import XCTest
@testable import Stitch

/// L16: full-width and Arabic-Indic digits all read as Int.max, so they weren't sorted as a series, and runs
/// longer than 18 digits were compared by their last 18 digits only.
final class SmartOrderDigitsTests: XCTestCase {
    func testFullWidthDigitsMakeASeries() throws {
        let s = try XCTUnwrap(SmartOrder.series(in: ["講義１０", "講義１", "講義２"]))
        XCTAssertEqual(s.order, [1, 2, 0])
    }

    func testArabicIndicDigitsMakeASeries() throws {
        let s = try XCTUnwrap(SmartOrder.series(in: ["درس ١٠", "درس ٢", "درس ١"]))
        XCTAssertEqual(s.order, [2, 1, 0])
    }

    func testLongRunsCompareByTheirWholeValue() throws {
        let s = try XCTUnwrap(SmartOrder.series(in: ["Scan 1234567890123456789012", "Scan 999999999999999999"]))
        XCTAssertEqual(s.order, [1, 0])
    }

    func testLeadingZerosStillMatchTheirNumber() throws {
        let s = try XCTUnwrap(SmartOrder.series(in: ["Week 10", "Week 02", "Week 1"]))
        XCTAssertEqual(s.order, [2, 1, 0])
    }
}
