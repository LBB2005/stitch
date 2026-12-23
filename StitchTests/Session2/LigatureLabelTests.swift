import XCTest
@testable import Stitch

/// MuPDF gives the second letter of an "fi"/"fl" ligature no width, and the piece's text read a zero-width letter
/// as a space: History said Moved “…the f rst day”.
final class LigatureLabelTests: XCTestCase {
    func testAPiecesTextKeepsLigatureLetters() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let url = fx.url("Lig.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw("Rent is due on the first day of the fifth month", in: ctx, at: CGPoint(x: 72, y: 700), size: 14)
        ctx.endPDFPage()
        ctx.closePDF()
        let doc = try MuPDFDocument(url: url)
        let items = PageItems.items(chars: try doc.chars(onPage: 0), objects: try doc.objects(onPage: 0), page: 0,
                                    pageSize: try doc.pageInfo(0).displaySize)
        let text = try XCTUnwrap(items.first { $0.kind == .text }).text
        XCTAssertTrue(text.contains("first day") && text.contains("fifth"), text)
    }
}
