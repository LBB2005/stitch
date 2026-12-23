import PDFKit
import XCTest
@testable import Stitch

/// Shrink drew each page upright through its turn (/Rotate), and the Quartz filter leaves images drawn under a
/// turned transform at full resolution: pages turned in Preview, in Stitch's Pages panel or by a scanner never
/// got smaller, and the Done screen said they couldn't fit.
final class ShrinkTurnedTests: XCTestCase {
    func testTurnedPagesShrinkLikeUprightOnes() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let upright = fx.heavyPDF("Photos.pdf", pages: 2, imagePixels: 2400)
        let doc = try XCTUnwrap(PDFDocument(url: upright))
        for i in 0..<doc.pageCount { doc.page(at: i)?.rotation = i == 0 ? 90 : 270 }
        let turned = fx.url("Turned.pdf")
        try PDFTools.save(doc, to: turned)

        let step = PDFShrinker.ladder[2]
        let shrunkUpright = fx.url("up-150.pdf"), shrunkTurned = fx.url("turned-150.pdf")
        try PDFShrinker.render(upright, step: step, to: shrunkUpright)
        try PDFShrinker.render(turned, step: step, to: shrunkTurned)
        let up = PDFTools.size(shrunkUpright), side = PDFTools.size(shrunkTurned)
        XCTAssertLessThan(up, PDFTools.size(upright) / 2, "the upright photos shrink")
        XCTAssertLessThan(Double(side), Double(up) * 1.3, "turned pages shrink as much (\(side) vs \(up) bytes)")

        // And they still look the way they did: same turn, same size on screen.
        let out = try XCTUnwrap(PDFDocument(url: shrunkTurned))
        for i in 0..<out.pageCount {
            let before = try XCTUnwrap(doc.page(at: i)), after = try XCTUnwrap(out.page(at: i))
            XCTAssertEqual(after.rotation, before.rotation)
            XCTAssertEqual(after.bounds(for: .cropBox).size, before.bounds(for: .cropBox).size)
        }
    }
}
