import PDFKit
import XCTest
@testable import Stitch

/// A white text box covers what's under it (Save redacts it). Ask AI must not send the covered text either:
/// not from the page's text, not from OCR of a scan, and not from a selection explained.
final class AICoverBoxTests: XCTestCase {
    private var fx: Fixtures!
    /// Holds the document open: a page only keeps a weak reference to it.
    private var open: PDFDocument?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    /// The page and the user-space box around "4417" in "Account 4417 page 1".
    private func coveredPage() throws -> (URL, PDFPage, CGRect) {
        let url = fx.textPDF("cover.pdf", pages: 1, label: "Account 4417")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        open = doc
        let page = try XCTUnwrap(doc.page(at: 0))
        let range = ((page.string ?? "") as NSString).range(of: "4417")
        XCTAssertNotEqual(range.location, NSNotFound)
        let box = try XCTUnwrap(page.selection(for: range)).bounds(for: page).insetBy(dx: -2, dy: -2)
        return (url, page, box)
    }

    func testCoveredWordsAreLeftOutOfThePageText() throws {
        let (_, page, box) = try coveredPage()
        let text = AIPages.text(of: page, without: [box])
        XCTAssertFalse(text.contains("4417"), text)
        XCTAssertTrue(text.contains("Account") && text.contains("page 1"), text)
        XCTAssertEqual(AIPages.text(of: page, without: []), page.string ?? "")
    }

    func testReadingThePDFLeavesOutCoveredWords() async throws {
        let (url, _, box) = try coveredPage()
        let pages = await AIPages.read(url: url, password: nil, covers: [0: [box]])
        XCTAssertEqual(pages.count, 1)
        XCTAssertFalse(pages[0].text.contains("4417"), pages[0].text)
        XCTAssertTrue(pages[0].text.contains("Account"), pages[0].text)
    }

    func testACoveredScanIsNotReadWithOCR() async throws {
        let url = fx.linkedPDF("scan.pdf", pages: 1, scans: [0], words: "Secret 4417")
        let open = await AIPages.read(url: url, password: nil)
        XCTAssertTrue(open.first?.text.contains("4417") == true, "OCR reads the scan: \(open.first?.text ?? "")")
        let covered = await AIPages.read(url: url, password: nil, covers: [0: [CGRect(x: 0, y: 0, width: 612, height: 792)]])
        XCTAssertFalse(covered.first?.text.contains("4417") == true, covered.first?.text ?? "")
    }

    func testAnExplainedSelectionLeavesOutCoveredWords() throws {
        let (_, page, box) = try coveredPage()
        let doc = try XCTUnwrap(page.document)
        let selection = try XCTUnwrap(page.selection(for: ((page.string ?? "") as NSString).range(of: "Account 4417 page")))
        XCTAssertTrue(selection.string?.contains("4417") == true)
        let text = AIPages.text(of: selection, in: doc, without: [0: [box]])
        XCTAssertFalse(text.contains("4417"), text)
        XCTAssertTrue(text.contains("Account") && text.contains("page"), text)
        XCTAssertEqual(AIPages.text(of: selection, in: doc, without: [:]), selection.string)
    }

    func testOnlyWhiteBoxesCover() {
        let rect = CGRect(x: 10, y: 10, width: 50, height: 20)
        let overlays = [
            Overlay(page: 1, rect: rect, rotation: 0, kind: .text(TextBox(text: "", whiteBackground: true))),
            Overlay(page: 1, rect: rect.offsetBy(dx: 100, dy: 0), rotation: 0, kind: .text(TextBox(text: "Hi"))),
            Overlay(page: 2, rect: rect, rotation: 0, kind: .text(TextBox(text: "New", whiteBackground: true))),
        ]
        let covers = AIPages.covers(in: overlays)
        XCTAssertEqual(covers, [1: [rect], 2: [rect]])
    }
}
