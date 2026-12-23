import PDFKit
import XCTest
@testable import Stitch

/// A page whose content has one more Q than q (some broken generators write that): the Q undid the q Stitch
/// wraps the page in, so the page's own cm carried over into the stamp, and PDFKit and Preview drew a signature
/// (200, 300) points away from where it was put. MuPDF ignored it, so Stitch's own reads looked right.
final class StrayRestoreStampTests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    func testASignatureLandsWhereItWasPutOnAPageWithAStrayQ() throws {
        for content in ["Q 1 0 0 1 200 300 cm BT /F1 12 Tf 10 10 Td (Body) Tj ET",
                        "Q Q 1 0 0 1 200 300 cm BT /F1 12 Tf 10 10 Td (Body) Tj ET",
                        "q Q Q 1 0 0 1 200 300 cm q BT /F1 12 Tf 10 10 Td (Body) Tj"] {
            let page = fx.url("Stray-\(UUID().uuidString.prefix(4)).pdf")
            try rawPDF(content: content).write(to: page)
            let rect = CGRect(x: 300, y: 100, width: 160, height: 40)
            let overlay = Overlay(page: 0, rect: rect, rotation: 0, kind: .signature(try signature()))
            let out = try SaveCopy.run(request(page, overlays: [overlay]))
            XCTAssertGreaterThan(darkPixels(out.url, in: rect), 50, "drawn where it was put: \(content)")
            XCTAssertEqual(darkPixels(out.url, in: rect.offsetBy(dx: 200, dy: 300)), 0, "not shifted by the page's cm")
            XCTAssertTrue(PDFDocument(url: out.url)?.page(at: 0)?.string?.contains("Body") ?? false, "the page's text is kept")
        }
    }

    // MARK: helpers (as in SecurityTests)

    private func request(_ original: URL, overlays: [Overlay]) throws -> SaveCopy.Request {
        let work = fx.dir.appendingPathComponent("work-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        return SaveCopy.Request(original: original, password: nil, overlays: overlays, fallbackFolder: fx.dir, workDir: work)
    }

    private func signature() throws -> Signature {
        try XCTUnwrap(Signature.drawn(strokes: [[CGPoint(x: 0, y: 0), CGPoint(x: 40, y: 20), CGPoint(x: 80, y: 5)],
                                                [CGPoint(x: 0, y: 20), CGPoint(x: 80, y: 0)]]))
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

    private func darkPixels(_ url: URL, in rect: CGRect) -> Int {
        guard let page = CGPDFDocument(url as CFURL)?.page(at: 1) else { return 0 }
        let box = page.getBoxRect(.mediaBox)
        let w = Int(box.width), h = Int(box.height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = ctx.data else { return 0 }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.drawPDFPage(page)
        let pixels = data.bindMemory(to: UInt8.self, capacity: w * h)
        var dark = 0
        for y in max(Int(rect.minY), 0)..<min(Int(rect.maxY), h) {
            let row = h - 1 - y
            for x in max(Int(rect.minX), 0)..<min(Int(rect.maxX), w) where pixels[row * w + x] < 128 { dark += 1 }
        }
        return dark
    }
}
