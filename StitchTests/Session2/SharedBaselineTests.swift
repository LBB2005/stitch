import XCTest
@testable import Stitch

/// MuPDF often makes each piece of one visual line its own line (a label and its value across a tab, a bullet and
/// its text). Editing such a block pushed every piece after the first a line lower, like a staircase, and the
/// taller result was shrunk to 80%.
final class SharedBaselineTests: XCTestCase {
    /// Rent: $1,200 per month / Deposit: $2,400 / Term: 12 months, labels at x 72, values at x 150.
    private var block: TextBlock {
        let rows: [(String, String, CGFloat)] = [("Rent:", "$1,200 per month", 192), ("Deposit:", "$2,400", 208),
                                                 ("Term:", "12 months", 224)]
        let lines = rows.flatMap { label, value, baseline in
            [TextLine(text: label, rect: CGRect(x: 72, y: baseline - 9, width: 40, height: 12), baseline: baseline, size: 12),
             TextLine(text: value, rect: CGRect(x: 150, y: baseline - 9, width: 100, height: 12), baseline: baseline, size: 12)]
        }
        let rect = lines.dropFirst().reduce(lines[0].rect) { $0.union($1.rect) }
        return TextBlock(page: 0, rect: rect, lines: lines, fontName: "Helvetica", exactFont: true, fontSize: 12,
                         argb: 0xFF00_0000)
    }

    func testPiecesOnOneLineStayOnIt() {
        let b = block
        var text = b.lines.map(\.text)
        text[1] = "$1,250 per month"
        let laid = TextLayout.layout(TextEdit(block: b, text: text.joined(separator: "\n")))
        let baselines = laid.baselines.map { $0 + laid.rect.minY }
        XCTAssertEqual(baselines, [192, 192, 208, 208, 224, 224], "each value beside its label")
        XCTAssertEqual(laid.lines.map(\.x), [0, 78, 0, 78, 0, 78])
        XCTAssertFalse(laid.shrunk, "nothing grew, so nothing shrinks")
        XCTAssertFalse(laid.grew)
    }

    func testAPieceThatWrapsStillPushesWhatFollows() {
        let b = block
        var text = b.lines.map(\.text)
        text[2] = "Deposit: the deposit is held by the landlord in a separate account and returned within thirty days"
        let laid = TextLayout.layout(TextEdit(block: b, text: text.joined(separator: "\n")))
        let baselines = laid.baselines.map { $0 + laid.rect.minY }
        XCTAssertEqual(baselines[0], baselines[1], "Rent and its value still share a row")
        XCTAssertGreaterThan(baselines.count, 6, "the long label wrapped")
        // The value that shared the wrapped label's line goes below it, not on top of the wrapped text.
        XCTAssertGreaterThan(baselines[baselines.count - 3], baselines[3], "below the wrapped label's first row")
    }
}
