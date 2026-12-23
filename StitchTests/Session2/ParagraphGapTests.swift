import CoreGraphics
import XCTest
@testable import Stitch

/// F3, found with Find → Replace All: a block MuPDF reads as one paragraph can hold two (a heading and its
/// text, or paragraphs with a gap). Edited text was redrawn at one average line pitch, so the gap was spread
/// across every line: lines moved, and the text no longer lined up with what was around it.
final class ParagraphGapTests: XCTestCase {
    /// Three lines at 14 pt: 16.8 apart, then a paragraph gap of 33.2.
    private func block() -> TextBlock {
        let baselines: [CGFloat] = [100, 116.8, 150]
        let lines = zip(["First line here", "Second line here", "New paragraph"], baselines).map { text, y in
            TextLine(text: text, rect: CGRect(x: 72, y: y - 11, width: 110, height: 14), baseline: y, size: 14)
        }
        return TextBlock(page: 0, rect: CGRect(x: 72, y: 89, width: 120, height: 65), lines: lines,
                         fontName: "Helvetica", exactFont: true, fontSize: 14, argb: 0xFF000000)
    }

    /// The baselines of the drawn stamp, top to bottom, measured by reading it back with MuPDF.
    private func drawnBaselines(_ edit: TextEdit) throws -> [CGFloat] {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let laid = TextLayout.layout(edit)
        let url = fx.url("stamp.pdf")
        try StampRenderer.write(size: laid.rect.size, to: url) { ctx in
            TextLayout.draw(laid, fontName: edit.block.fontName, color: edit.block.color, in: ctx)
        }
        let chars = try MuPDFDocument(url: url).chars(onPage: 0).filter { !$0.scalar.properties.isWhitespace }
        var seen: [CGFloat] = []
        for y in chars.map({ ($0.origin.y * 10).rounded() / 10 }) where !seen.contains(where: { abs($0 - y) < 1 }) { seen.append(y) }
        return seen.sorted()
    }

    func testTheLinePitchIgnoresAParagraphGap() {
        XCTAssertEqual(block().lineHeight, 16.8, accuracy: 0.01)
    }

    func testAnEditKeepsTheParagraphGap() throws {
        let b = block()
        let ys = try drawnBaselines(TextEdit(block: b, text: "First line here\nSecond line there\nNew paragraph"))
        XCTAssertEqual(ys.count, 3)
        XCTAssertEqual(ys[1] - ys[0], 16.8, accuracy: 0.6)
        XCTAssertEqual(ys[2] - ys[1], 33.2, accuracy: 0.6)
    }

    func testALineThatWrapsPushesTheNextParagraphDownByOneLine() throws {
        let b = block()
        let long = "Second line that is now much too long to fit"
        let ys = try drawnBaselines(TextEdit(block: b, text: "First line here\n\(long)\nNew paragraph"))
        XCTAssertGreaterThanOrEqual(ys.count, 4)
        for i in 1..<(ys.count - 1) { XCTAssertEqual(ys[i] - ys[i - 1], ys[1] - ys[0], accuracy: 0.6, "line pitch") }
        XCTAssertEqual(ys[ys.count - 1] - ys[ys.count - 2], (ys[1] - ys[0]) * 33.2 / 16.8, accuracy: 0.8, "the gap is kept")
    }
}
