import PDFKit
import XCTest
@testable import Stitch

/// M4: OCRService writes its recognised words in invisible render mode, but MuPDF's structured text still
/// records them, so Edit Text treated a searchable scan as typed text: the "This page is a scan" hint never
/// showed, and editing a line stamped visible text over the scanned words, which were still there.
@MainActor
final class BugScanM4Tests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    func testStitchsInvisibleOCRTextIsNotEditable() throws {
        let scan = fx.scannedPDF("scan.pdf", words: "Mitochondria powerhouse")
        let searchable = fx.url("searchable.pdf")
        XCTAssertEqual(try OCRService.makeSearchable(scan, to: searchable) { _, _ in }, 1, "fixture: the scan gets OCR text")

        // Find still has the words (PDFKit reads invisible text), and MuPDF still extracts them.
        let page = try XCTUnwrap(PDFDocument(url: searchable)?.page(at: 0))
        XCTAssertTrue(page.string?.localizedCaseInsensitiveContains("Mitochondria") ?? false, "fixture: page text is \(page.string ?? "nil")")
        let chars = try MuPDFDocument(url: searchable).chars(onPage: 0)
        XCTAssertFalse(chars.isEmpty, "fixture: MuPDF extracts the invisible OCR letters")

        let session = try EditSession(original: searchable, password: nil)
        defer { session.close() }
        let blocks = session.blocks(onPage: 0)
        XCTAssertTrue(blocks.isEmpty, "invisible OCR text came back as editable blocks: \(blocks.map(\.text))")
        let textItems = session.items(onPage: 0).filter { $0.kind == .text }
        XCTAssertTrue(textItems.isEmpty, "invisible OCR text came back as movable text: \(textItems.map(\.text))")
    }

    func testTypedTextStaysEditable() throws {
        let session = try EditSession(original: fx.textPDF("typed.pdf", pages: 1, label: "Typed"), password: nil)
        defer { session.close() }
        XCTAssertTrue(session.blocks(onPage: 0).contains { $0.text.contains("Typed page 1") })
        XCTAssertTrue(session.items(onPage: 0).contains { $0.kind == .text && $0.text.contains("Typed page 1") })
    }
}
