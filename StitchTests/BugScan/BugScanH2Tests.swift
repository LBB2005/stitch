import AppKit
import PDFKit
import XCTest
@testable import Stitch

/// H2: shrink-to-fit and OCR redraw pages with CoreGraphics, which never draws annotations, and only links
/// were put back. Filled form fields, comments (FreeText) and Preview signatures vanished from the output.
final class BugScanH2Tests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private let commentBox = CGRect(x: 72, y: 200, width: 320, height: 40)

    /// Adds a FreeText comment saying `text` in `commentBox` on page 1.
    private func addComment(_ text: String, to src: URL, writing out: URL) throws {
        let doc = try XCTUnwrap(PDFDocument(url: src))
        let note = PDFAnnotation(bounds: commentBox, forType: .freeText, withProperties: nil)
        note.contents = text
        note.font = NSFont(name: "Helvetica", size: 18)
        note.fontColor = .black
        note.color = .clear
        try XCTUnwrap(doc.page(at: 0)).addAnnotation(note)
        XCTAssertTrue(doc.write(to: out))
    }

    /// Dark pixels inside `rect` (page space) when PDFKit draws page 1 the way a viewer shows it,
    /// annotations included. Counts what's on the page whether it's still an annotation or flattened.
    private func ink(in rect: CGRect, of url: URL) throws -> Int {
        let page = try XCTUnwrap(PDFDocument(url: url)?.page(at: 0))
        let bounds = page.bounds(for: .mediaBox)
        let w = Int(bounds.width), h = Int(bounds.height)
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        page.draw(with: .mediaBox, to: ctx)
        NSGraphicsContext.restoreGraphicsState()
        let pixels = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
        var dark = 0
        // Bitmap rows run top to bottom; page y runs bottom to top.
        for y in Int(rect.minY)..<Int(rect.maxY) {
            let row = h - 1 - y
            for x in Int(rect.minX)..<Int(rect.maxX) {
                let p = pixels + row * w * 4 + x * 4
                if Int(p[0]) + Int(p[1]) + Int(p[2]) < 3 * 128 { dark += 1 }
            }
        }
        return dark
    }

    /// Text the page carries, as page text or as annotation contents / field values.
    private func allText(_ url: URL) throws -> String {
        let page = try XCTUnwrap(PDFDocument(url: url)?.page(at: 0))
        let annotationText = page.annotations.compactMap { [$0.contents, $0.widgetStringValue].compactMap { $0 }.joined(separator: " ") }
        return ([page.string ?? ""] + annotationText).joined(separator: " ")
    }

    func testShrinkKeepsFilledFieldsAndComments() throws {
        // A form filled the way Stitch's Save Copy (without flatten) fills it: the value lives in a widget.
        let form = fx.formPDF("Form.pdf")
        let mu = try MuPDFDocument(url: form)
        try mu.setField("First Name", to: "Jane Doe")
        let filled = fx.url("Filled.pdf")
        try mu.save(to: filled)
        let src = fx.url("Filled-commented.pdf")
        try addComment("Approved by Jane", to: filled, writing: src)

        let fieldBox = CGRect(x: 72, y: 600, width: 240, height: 22)
        XCTAssertGreaterThan(try ink(in: fieldBox, of: src), 20, "fixture: the filled field shows")
        XCTAssertGreaterThan(try ink(in: commentBox, of: src), 20, "fixture: the comment shows")

        let out = fx.url("Shrunk.pdf")
        try PDFShrinker.render(src, step: PDFShrinker.ladder[0], to: out)

        XCTAssertGreaterThan(try ink(in: fieldBox, of: out), 20, "the filled value is gone after shrinking")
        XCTAssertGreaterThan(try ink(in: commentBox, of: out), 20, "the comment is gone after shrinking")
        let text = try allText(out)
        XCTAssertTrue(text.contains("Jane Doe"), "shrunk page text: \(text)")
        XCTAssertTrue(text.contains("Approved by Jane"), "shrunk page text: \(text)")
    }

    func testOCRKeepsACommentOnAScannedPage() throws {
        // A scan with nothing but a picture of words, then commented on in a viewer.
        let scan = fx.scannedPDF("Scan.pdf", words: "Scanned words")
        let src = fx.url("Scan-commented.pdf")
        try addComment("Approved by Jane", to: scan, writing: src)
        XCTAssertGreaterThan(try ink(in: commentBox, of: src), 20, "fixture: the comment shows")

        let out = fx.url("Searchable.pdf")
        let recognised = try OCRService.makeSearchable(src, to: out) { _, _ in }
        XCTAssertEqual(recognised, 1)
        XCTAssertTrue((PDFDocument(url: out)?.page(at: 0)?.string ?? "").contains("Scanned"), "fixture: the page was OCR'd")

        XCTAssertGreaterThan(try ink(in: commentBox, of: out), 20, "the comment is gone after OCR")
    }
}
