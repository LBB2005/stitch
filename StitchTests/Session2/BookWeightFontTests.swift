import XCTest
@testable import Stitch

/// "Book" is a weight name (Gotham Book, Futura Book, Circular Book), mostly of sans-serif fonts, but the
/// fallback treated any font with "book" in its name as serif: editing text set in Gotham-Book typed Times.
final class BookWeightFontTests: XCTestCase {
    private func family(_ ps: String) -> String {
        CTFontCopyFamilyName(CTFontCreateWithName(ps as CFString, 12, nil)) as String
    }

    func testABookWeightSansFallsBackToASans() {
        let m = FontMatcher.match(pdfFontName: "ABCDEF+Gotham-Book", bold: false, italic: false, serif: false, mono: false)
        XCTAssertFalse(m.exact)
        XCTAssertEqual(family(m.postScriptName), "Helvetica")
    }

    func testBookAntiquaIsStillSerif() {
        let m = FontMatcher.match(pdfFontName: "BookAntiquaXYZ-Regular", bold: false, italic: false, serif: false, mono: false)
        XCTAssertEqual(family(m.postScriptName), "Times New Roman")
    }

    func testAFontMarkedSerifIsSerifWhateverItsName() {
        let m = FontMatcher.match(pdfFontName: "Mystery-Book", bold: false, italic: false, serif: true, mono: false)
        XCTAssertEqual(family(m.postScriptName), "Times New Roman")
    }
}
