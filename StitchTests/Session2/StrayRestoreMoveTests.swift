import PDFKit
import XCTest
@testable import Stitch

/// The stray-Q fix for stamps, checked on the other path that draws after a page's content: moving a piece in
/// Edit PDF (the page is kept as a form, the piece redacted, then drawn back shifted).
final class StrayRestoreMoveTests: XCTestCase {
    func testAMovedPieceLandsWhereItWasDraggedOnAPageWithAStrayQ() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let content = "Q 1 0 0 1 200 300 cm BT /F1 12 Tf 10 10 Td (Body) Tj ET BT /F1 12 Tf 10 200 Td (Other) Tj ET"
        let src = fx.url("StrayMove.pdf")
        try rawPDF(content: content).write(to: src)
        let doc = try MuPDFDocument(url: src)
        let blocks = TextLayout.blocks(from: try doc.chars(onPage: 0), page: 0)
        let body = try XCTUnwrap(blocks.first { $0.text.contains("Body") }, "\(blocks.map(\.text))")
        try PageItems.apply([PageMove(page: 0, source: body.rect, offset: CGSize(width: 100, height: 0))], edits: [], to: doc)
        let out = fx.url("moved.pdf")
        try doc.save(to: out)

        let saved = try XCTUnwrap(PDFDocument(url: out))
        let page = try XCTUnwrap(saved.page(at: 0))
        let moved = try XCTUnwrap(saved.findString("Body", withOptions: []).first).bounds(for: page)
        XCTAssertEqual(moved.minX, 310, accuracy: 3, "user x 210 moved right by 100: \(moved)")
        XCTAssertEqual(moved.minY, 310, accuracy: 4, "same height: \(moved)")
        let other = try XCTUnwrap(saved.findString("Other", withOptions: []).first).bounds(for: page)
        XCTAssertEqual(other.minX, 210, accuracy: 3, "the other piece stays: \(other)")
        XCTAssertEqual(other.minY, 500, accuracy: 4, "the other piece stays: \(other)")
    }

    private func rawPDF(content: String) -> Data {
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>",
            "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        ]
        var pdf = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (i, body) in objects.enumerated() {
            offsets.append(pdf.utf8.count)
            pdf += "\(i + 1) 0 obj\n\(body)\nendobj\n"
        }
        let xref = pdf.utf8.count
        pdf += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for o in offsets { pdf += String(format: "%010d 00000 n \n", o) }
        pdf += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(pdf.utf8)
    }
}
