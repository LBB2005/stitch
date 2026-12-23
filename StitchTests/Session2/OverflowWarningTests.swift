import PDFKit
import XCTest
@testable import Stitch

/// The "new text is longer and now overlaps other content" warning checked the newest edit, not the one just
/// changed: making an earlier edit long enough to run over the next paragraph said nothing.
@MainActor
final class OverflowWarningTests: XCTestCase {
    func testLengtheningAnEarlierEditOverAnotherParagraphWarns() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let url = fx.url("Two.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw("The first paragraph sits up here", in: ctx, at: CGPoint(x: 72, y: 700), size: 12)
        fx.draw("The second paragraph sits below", in: ctx, at: CGPoint(x: 72, y: 640), size: 12)
        ctx.endPDFPage()
        ctx.closePDF()

        let session = try EditSession(original: url, password: nil)
        defer { session.close() }
        var warnings = 0
        session.onOverflow = { warnings += 1 }
        // Display space, y down: the top paragraph first.
        let blocks = session.blocks(onPage: 0).sorted { $0.rect.minY < $1.rect.minY }
        XCTAssertEqual(blocks.count, 2)
        session.commitText("The first paragraph, edited", for: blocks[0], editing: nil)
        session.commitText("The second paragraph, edited", for: blocks[1], editing: nil)
        XCTAssertEqual(warnings, 0, "both still fit")

        let first = try XCTUnwrap(session.textEdits.first { $0.block.rect == blocks[0].rect })
        let long = Array(repeating: "This sentence makes the first paragraph much longer than it was.", count: 6)
            .joined(separator: " ")
        session.commitText(long, for: blocks[0], editing: first)
        XCTAssertEqual(warnings, 1, "the first paragraph now runs over the second")
    }
}
