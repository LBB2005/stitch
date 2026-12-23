import PDFKit
import XCTest
@testable import Stitch

/// "Make scans searchable" skipped scanned pages that carry a few characters of real text (a Bates number like
/// "SMITH-001", "Page 1 of 3", a fax header): the body stayed a picture, yet the Done screen said "searchable".
final class OCRStampedScanTests: XCTestCase {
    /// Pages that are a scan of `words` with a small line of real text stamped at the foot.
    private func stampedScan(_ fx: Fixtures, pages: Int) -> URL {
        let url = fx.url("Stamped.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        for p in 1...pages {
            ctx.beginPDFPage(nil)
            ctx.draw(fx.textImage("Tenant pays rent", width: 1700, height: 2200), in: box)
            fx.draw("SMITH-00\(p)", in: ctx, at: CGPoint(x: 520, y: 20), size: 8)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    func testAStampedScanIsRecognisedWithoutDoublingTheStamp() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let src = stampedScan(fx, pages: 2)
        let out = fx.url("ocr.pdf")
        XCTAssertEqual(try OCRService.makeSearchable(src, to: out) { _, _ in }, 2)
        let doc = try XCTUnwrap(PDFDocument(url: out))
        for i in 0..<2 {
            let text = doc.page(at: i)?.string ?? ""
            XCTAssertTrue(text.localizedCaseInsensitiveContains("tenant"), "page \(i + 1): \(text)")
            XCTAssertEqual(text.components(separatedBy: "SMITH-00\(i + 1)").count - 1, 1, "the stamp once: \(text)")
        }
    }

    func testTheDoneScreenDoesntCallAStampedScanSearchable() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let src = stampedScan(fx, pages: 1)
        let options = JobOptions(ocr: false, shrink: false, targetBytes: 30_000_000, stripLocation: false, folder: fx.dir,
                                 baseName: "Out")
        let final = try Pipeline.finalizePDF(src, outline: [], options: options, workDir: fx.dir) { _ in }
        XCTAssertFalse(final.searchable)
    }

    func testATextPageWithAPictureIsLeftAlone() throws {
        // A page of real text with a photo on half of it has plenty of text for its size: no OCR.
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let src = fx.heavyPDF("Photo page.pdf", pages: 1)
        let out = fx.url("ocr.pdf")
        XCTAssertEqual(try OCRService.makeSearchable(src, to: out) { _, _ in }, 0)
    }
}
