import PDFKit
import XCTest
@testable import Stitch

/// Moving a piece took along part of a neighbouring text edit that had grown into it: the move lifted its region
/// from a page that already had the neighbour's new text stamped on it.
final class MoveNeighbourTests: XCTestCase {
    func testMovingAPieceLeavesANeighboursGrownTextWhereItIs() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let url = fx.url("Two.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw("Alpha opening line of the paragraph", in: ctx, at: CGPoint(x: 72, y: 700), size: 12)
        fx.draw("Zulu sits just below it", in: ctx, at: CGPoint(x: 72, y: 676), size: 12)
        ctx.endPDFPage()
        ctx.closePDF()

        let doc = try MuPDFDocument(url: url)
        let chars = try doc.chars(onPage: 0)
        let blocks = TextLayout.blocks(from: chars, page: 0)
        let alpha = try XCTUnwrap(blocks.first { $0.text.contains("Alpha") })
        let edit = TextEdit(block: alpha, text: "Alpha " + Array(repeating: "kappa", count: 30).joined(separator: " "))
        XCTAssertTrue(TextLayout.layout(edit).grew, "the new text runs down over Zulu")
        let items = PageItems.items(chars: chars, objects: try doc.objects(onPage: 0), page: 0,
                                    pageSize: try doc.pageInfo(0).displaySize)
        let zulu = try XCTUnwrap(items.first { $0.text.contains("Zulu") })
        XCTAssertFalse(zulu.rect.intersects(alpha.rect))

        try StampRenderer.apply([edit], moves: [PageMove(page: 0, source: zulu.rect, offset: CGSize(width: 0, height: 300))],
                                to: doc, workDir: fx.dir)
        let out = fx.url("out.pdf")
        try doc.save(to: out)

        let after = TextLayout.blocks(from: try MuPDFDocument(url: out).chars(onPage: 0), page: 0)
        let low = after.filter { $0.rect.minY > zulu.rect.minY + 200 }
        XCTAssertEqual(low.map(\.text), ["Zulu sits just below it"], "only Zulu moved down")
        let kappas = after.map { $0.text.components(separatedBy: "kappa").count - 1 }.reduce(0, +)
        XCTAssertEqual(kappas, 30, "all of Alpha's new text is still on the page")
        XCTAssertTrue(after.filter { $0.text.contains("kappa") }.allSatisfy { $0.rect.maxY < zulu.rect.maxY + 100 })
    }

    func testAnEditInsideAMovedPieceGoesWithIt() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let url = fx.url("One.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw("Heading to move", in: ctx, at: CGPoint(x: 72, y: 700), size: 14)
        ctx.endPDFPage()
        ctx.closePDF()
        let doc = try MuPDFDocument(url: url)
        let chars = try doc.chars(onPage: 0)
        let block = try XCTUnwrap(TextLayout.blocks(from: chars, page: 0).first)
        let item = try XCTUnwrap(PageItems.items(chars: chars, objects: [], page: 0,
                                                 pageSize: try doc.pageInfo(0).displaySize).first)
        let edit = TextEdit(block: block, text: "Heading that was moved")
        try StampRenderer.apply([edit], moves: [PageMove(page: 0, source: item.rect, offset: CGSize(width: 0, height: 400))],
                                to: doc, workDir: fx.dir)
        let out = fx.url("out.pdf")
        try doc.save(to: out)
        let after = TextLayout.blocks(from: try MuPDFDocument(url: out).chars(onPage: 0), page: 0)
        XCTAssertEqual(after.map { $0.text.replacingOccurrences(of: "\n", with: " ") }, ["Heading that was moved"])
        XCTAssertEqual(try XCTUnwrap(after.first).rect.minY, block.rect.minY + 400, accuracy: 3)

        let doc2 = try MuPDFDocument(url: url)
        try StampRenderer.apply([edit], moves: [PageMove(page: 0, source: item.rect, offset: .zero, deleted: true)],
                                to: doc2, workDir: fx.dir)
        let out2 = fx.url("out2.pdf")
        try doc2.save(to: out2)
        XCTAssertEqual(try MuPDFDocument(url: out2).chars(onPage: 0).filter { !$0.invisible }.count, 0, "deleted with its edit")
    }
}
