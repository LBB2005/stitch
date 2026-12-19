import PDFKit
import XCTest
@testable import Stitch

/// M3: each text edit used to remove its block's old text and then stamp its new text, one edit after
/// another. MuPDF's text removal also filters Form XObjects, so a later edit's removal bands erased the
/// letters of an earlier edit's stamp that reached into them.
final class BugScanM3Tests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    /// Edit A ("The quick brown fox") grows down over the next block; edit B ("Keep this line") is applied
    /// after it. Every line of A's new text must survive B's removal, as it does when A is the only edit.
    func testLaterEditsRemovalKeepsAnEarlierEditsStamp() throws {
        let src = fx.textAndImagePDF("Text.pdf")
        let blocks = TextLayout.blocks(from: try MuPDFDocument(url: src).chars(onPage: 0), page: 0)
        let fox = try XCTUnwrap(blocks.first { $0.text.contains("quick brown fox") })
        let keep = try XCTUnwrap(blocks.first { $0.text.contains("Keep this line") })
        let a = TextEdit(block: fox, text: "One\nTwo\nThree\nFour\nFive\nSix")
        let b = TextEdit(block: keep, text: "Kept this line")

        // A's laid-out text really does reach into B's removal bands (the scan's trigger).
        let laid = TextLayout.layout(a)
        XCTAssertTrue(keep.removalRects.contains { $0.intersects(laid.rect) }, "fixture: A grows into B")

        // Control: A alone keeps every line.
        let alone = try text(after: [a], src: src, name: "alone.pdf")
        for word in ["One", "Two", "Three", "Four", "Five", "Six"] {
            XCTAssertTrue(alone.contains(word), "A alone: \(word) missing from \(alone)")
        }

        // A then B: B's new text is there, and none of A's letters were erased by B's removal.
        let both = try text(after: [a, b], src: src, name: "both.pdf")
        XCTAssertTrue(both.contains("Kept this line"), both)
        XCTAssertFalse(both.contains("Keep this line"), both)
        for word in ["One", "Two", "Three", "Four", "Five", "Six"] {
            XCTAssertTrue(both.contains(word), "A then B: \(word) erased; page text: \(both)")
        }
    }

    /// The page's text, read back by MuPDF, after the edits are applied through StampRenderer and saved.
    private func text(after edits: [TextEdit], src: URL, name: String) throws -> String {
        let doc = try MuPDFDocument(url: src)
        try StampRenderer.apply(edits, to: doc, workDir: fx.dir)
        let out = fx.url(name)
        try doc.save(to: out)
        let chars = try MuPDFDocument(url: out).chars(onPage: 0)
        let lines = TextLayout.blocks(from: chars, page: 0).flatMap(\.lines).map(\.text)
        return lines.joined(separator: " | ")
    }
}
