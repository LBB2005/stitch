import PDFKit
import XCTest
@testable import Stitch

/// L5: MuPDF's redaction (how an edited line's old text is removed) also deletes every link and FreeText
/// comment box touching the area, so editing a paragraph that held a hyperlink silently dropped the link.
@MainActor
final class KeepLinksTests: XCTestCase {
    func testEditingALineKeepsItsLinkAndCommentBox() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let flat = fx.url("flat.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(flat as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw("Read the terms at example.com today", in: ctx, at: CGPoint(x: 72, y: 600), size: 14)
        ctx.endPDFPage()
        ctx.closePDF()
        let doc = try XCTUnwrap(PDFDocument(url: flat))
        let page = try XCTUnwrap(doc.page(at: 0))
        let link = PDFAnnotation(bounds: CGRect(x: 160, y: 596, width: 90, height: 16), forType: .link, withProperties: nil)
        link.url = URL(string: "https://example.com/terms")
        page.addAnnotation(link)
        let note = PDFAnnotation(bounds: CGRect(x: 70, y: 590, width: 120, height: 30), forType: .freeText, withProperties: nil)
        note.contents = "Check this"
        page.addAnnotation(note)
        let url = fx.url("Terms.pdf")
        XCTAssertTrue(doc.write(to: url))

        let session = try EditSession(original: url, password: nil)
        defer { session.close() }
        let block = try XCTUnwrap(session.blocks(onPage: 0).first)
        session.commitText("Read the new terms at example.com today", for: block, editing: nil)
        let out = try SaveCopy.run(session.saveRequest(fallbackFolder: fx.dir)).url

        let saved = try XCTUnwrap(PDFDocument(url: out)?.page(at: 0))
        let links = saved.annotations.filter { $0.type == "Link" }
        XCTAssertEqual(links.compactMap(\.url?.absoluteString), ["https://example.com/terms"], "the link is still there")
        XCTAssertEqual(saved.annotations.filter { $0.type == "FreeText" }.map(\.contents), ["Check this"])
        XCTAssertTrue(saved.string?.contains("new terms") == true, "and the edit was made")
    }
}
