import XCTest
@testable import Stitch

/// Find (PDFKit, full case folding) matched "strasse" in "Hauptstraße", but Replace (letter-by-letter
/// lowercasing) found nothing, so it said "Couldn't find that text in the PDF to replace it".
final class FindSharpSTests: XCTestCase {
    func testIgnoringCaseSsMatchesSharpS() {
        for query in ["strasse", "STRASSE", "straße", "STRAẞE"] {
            XCTAssertEqual(FindReplace.matches(of: query, in: "Hauptstraße 5", caseSensitive: false), [5..<11], query)
        }
        XCTAssertEqual(FindReplace.matches(of: "maße", in: "MASSE", caseSensitive: false), [0..<5])
    }

    func testReplaceFindsItToo() {
        XCTAssertEqual(FindReplace.replaceAll("strasse", with: "Weg", in: "Hauptstraße 5", caseSensitive: false).text,
                       "HauptWeg 5")
    }

    func testMatchingCaseStaysLiteral() {
        XCTAssertEqual(FindReplace.matches(of: "strasse", in: "Hauptstraße", caseSensitive: true), [])
        XCTAssertEqual(FindReplace.matches(of: "straße", in: "Hauptstraße", caseSensitive: true), [5..<11])
    }
}
