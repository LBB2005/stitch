import PDFKit
import XCTest
@testable import Stitch

/// OCR replaced each page it recognised with a fresh page that had no annotations: a web link or a link to
/// another page on a scanned page disappeared.
final class OCRKeepsLinksTests: XCTestCase {
    func testLinksOnARecognisedPageStay() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let linked = fx.linkedPDF("Linked.pdf", pages: 3, scans: [1])
        let doc = try XCTUnwrap(PDFDocument(url: linked))
        let web = PDFAnnotation(bounds: CGRect(x: 100, y: 120, width: 200, height: 20), forType: .link, withProperties: nil)
        web.url = URL(string: "https://example.com/readings")
        try XCTUnwrap(doc.page(at: 1)).addAnnotation(web)
        let src = fx.url("Linked-web.pdf")
        try PDFTools.save(doc, to: src)

        let out = fx.url("ocr.pdf")
        XCTAssertEqual(try OCRService.makeSearchable(src, to: out) { _, _ in }, 1)
        let result = try XCTUnwrap(PDFDocument(url: out))
        let page = try XCTUnwrap(result.page(at: 1))
        XCTAssertTrue(page.string?.contains("Scanned") ?? false, "the page was recognised")
        let links = page.annotations.filter { $0.type == "Link" }
        let targets = links.compactMap { $0.destination?.page.map { result.index(for: $0) } }.sorted()
        XCTAssertEqual(targets, [0, 1, 2], "its links to other pages")
        let url = try XCTUnwrap(links.first { $0.url != nil }, "its web link")
        XCTAssertEqual(url.url?.absoluteString, "https://example.com/readings")
        XCTAssertEqual(url.bounds.minX, 100, accuracy: 1)
        XCTAssertEqual(url.bounds.minY, 120, accuracy: 1)
        // Links on the other pages still go to all three.
        for i in [0, 2] {
            let others = try XCTUnwrap(result.page(at: i)).annotations.compactMap { $0.destination?.page.map { result.index(for: $0) } }
            XCTAssertEqual(others.sorted(), [0, 1, 2])
        }
    }
}
