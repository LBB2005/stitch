import CoreText
import XCTest
@testable import Stitch

/// F2, found with Find → Replace All: text in the system font (what Pages, TextEdit and most Mac apps write:
/// `.SFNS-Regular`) came back in Times after an edit. CoreText resolves `.SFNS-Regular` by name to Times New
/// Roman, and MuPDF marks a font serif unless its OS/2 table says otherwise, so the fallback was Times too.
final class SystemFontMatchTests: XCTestCase {
    private func family(_ postScriptName: String) -> String {
        CTFontCopyFamilyName(CTFontCreateWithName(postScriptName as CFString, 12, nil)) as String
    }

    func testTheSystemFontStaysTheSystemFont() {
        for raw in ["AAAAAB+.SFNS-Regular", ".SFNSText-Regular", "SFPro-Regular", "SFProText-Regular", ".SFUI-Regular"] {
            let m = FontMatcher.match(pdfFontName: raw, bold: false, italic: false, serif: true, mono: false)
            XCTAssertNotEqual(family(m.postScriptName), "Times New Roman", raw)
            XCTAssertTrue(m.postScriptName.hasPrefix(".AppleSystemUIFont"), "\(raw) → \(m.postScriptName)")
        }
    }

    func testWeightsAndItalicsCarryOver() {
        let bold = FontMatcher.match(pdfFontName: "AAAAAC+.SFNS-Bold", bold: false, italic: false, serif: true, mono: false)
        XCTAssertEqual(bold.postScriptName, ".AppleSystemUIFontBold")
        let semibold = FontMatcher.match(pdfFontName: "SFPro-Semibold", bold: false, italic: false, serif: true, mono: false)
        XCTAssertEqual(semibold.postScriptName, ".AppleSystemUIFontBold")
        let italic = FontMatcher.match(pdfFontName: ".SFNS-RegularItalic", bold: false, italic: false, serif: true, mono: false)
        XCTAssertEqual(italic.postScriptName, ".AppleSystemUIFontItalic")
    }

    /// End to end: text a Mac app wrote in the system font, edited and saved, is still the system font.
    @MainActor
    func testAnEditedSystemFontBlockIsSavedInTheSystemFont() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let url = fx.url("System.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        let font = CTFontCreateUIFontForLanguage(.system, 14, nil)!
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: "The tenant pays rent", attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        ctx.textPosition = CGPoint(x: 72, y: 600)
        CTLineDraw(line, ctx)
        ctx.endPDFPage()
        ctx.closePDF()

        let session = try EditSession(original: url, password: nil)
        defer { session.close() }
        let block = try XCTUnwrap(session.blocks(onPage: 0).first)
        XCTAssertTrue(block.fontName.hasPrefix(".AppleSystemUIFont"), block.fontName)
        session.commitText("The renter pays rent", for: block, editing: nil)
        let out = try SaveCopy.run(session.saveRequest(fallbackFolder: fx.dir)).url
        let fonts = try MuPDFDocument(url: out).chars(onPage: 0).filter { !$0.scalar.properties.isWhitespace }.map(\.fontName)
        XCTAssertFalse(fonts.isEmpty)
        XCTAssertTrue(fonts.allSatisfy { $0.contains("SFNS") }, Set(fonts).description)
    }

    func testOtherFontsAreUnchanged() {
        XCTAssertEqual(FontMatcher.match(pdfFontName: "ABCDEF+Helvetica", bold: false, italic: false, serif: false, mono: false).postScriptName,
                       "Helvetica")
        XCTAssertEqual(family(FontMatcher.match(pdfFontName: "TimesNewRomanPSMT", bold: false, italic: false, serif: true, mono: false).postScriptName),
                       "Times New Roman")
    }
}
