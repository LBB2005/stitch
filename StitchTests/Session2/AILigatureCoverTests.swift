import XCTest
import PDFKit
import CoreText
@testable import Stitch

/// Text under a white box isn't sent, even where PDFKit gives a character no bounds: after a ligature (Hoefler
/// Text's "ffi") the rest of the line has none, and Times gives some letters a box with no height.
final class AILigatureCoverTests: XCTestCase {
    private var open: PDFDocument?

    /// One page, a line of text per font at the given baselines.
    private func page(_ lines: [(font: String, y: CGFloat)]) throws -> PDFPage {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let consumer = try XCTUnwrap(CGDataConsumer(data: data as CFMutableData))
        let ctx = try XCTUnwrap(CGContext(consumer: consumer, mediaBox: &box, nil))
        ctx.beginPDFPage(nil)
        for line in lines {
            let font = CTFontCreateWithName(line.font as CFString, 28, nil)
            let text = NSAttributedString(string: "office file flow", attributes: [.font: font, .ligature: 1])
            ctx.textPosition = CGPoint(x: 60, y: line.y)
            CTLineDraw(CTLineCreateWithAttributedString(text), ctx)
        }
        ctx.endPDFPage()
        ctx.closePDF()
        let doc = try XCTUnwrap(PDFDocument(data: data as Data))
        open = doc
        return try XCTUnwrap(doc.page(at: 0))
    }

    private func letters(_ s: String) -> String { s.filter { !$0.isWhitespace } }

    func testALigatureLineUnderABoxIsNotSent() throws {
        let page = try page([("HoeflerText-Regular", 600)])
        XCTAssertFalse(letters(page.string ?? "").isEmpty, "the line has text")
        let sent = AIPages.text(of: page, without: [CGRect(x: 40, y: 585, width: 420, height: 45)])
        XCTAssertEqual(letters(sent), "", sent)
    }

    func testLettersWithFlatBoundsUnderABoxAreNotSent() throws {
        let page = try page([("Times-Roman", 600)])
        let sent = AIPages.text(of: page, without: [CGRect(x: 40, y: 585, width: 420, height: 45)])
        XCTAssertEqual(letters(sent), "", sent)
    }

    func testALineBesideTheBoxIsStillSent() throws {
        let page = try page([("HoeflerText-Regular", 600), ("HoeflerText-Regular", 400)])
        let sent = AIPages.text(of: page, without: [CGRect(x: 40, y: 585, width: 420, height: 45)])
        XCTAssertTrue(letters(sent).contains("fileflow"), sent)
    }
}
