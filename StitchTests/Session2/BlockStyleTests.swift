import XCTest
@testable import Stitch

/// An edited block was redrawn in the font of its first letter: a Wingdings bullet turned the whole list into
/// symbols, a Symbol "•" turned Times into Helvetica, and a bold "Note:" made the paragraph bold.
final class BlockStyleTests: XCTestCase {
    private func chars(_ runs: [(String, font: String, bold: Bool, serif: Bool)], line: Int = 0) -> [MuPDFDocument.Char] {
        var x: CGFloat = 72
        return runs.flatMap { run in
            run.0.unicodeScalars.map { s -> MuPDFDocument.Char in
                defer { x += 6 }
                return MuPDFDocument.Char(scalar: s, box: CGRect(x: x, y: 100, width: 6, height: 12),
                                          origin: CGPoint(x: x, y: 110), size: 12, argb: 0xFF00_0000, block: 0, line: line,
                                          fontName: run.font, bold: run.bold, italic: false, serif: run.serif, mono: false)
            }
        }
    }

    func testASymbolBulletDoesntSetTheFont() throws {
        let block = try XCTUnwrap(TextLayout.blocks(from: chars([("§", "Wingdings-Regular", false, false),
                                                                  (" Pay the rent on the first day", "TimesNewRomanPSMT", false, true)]),
                                                    page: 0).first)
        XCTAssertFalse(block.fontName.lowercased().contains("wingdings"), block.fontName)
        XCTAssertTrue(block.fontName.lowercased().contains("times"), block.fontName)
    }

    func testAWordsBulletInSymbolKeepsTheTextsSerif() throws {
        let block = try XCTUnwrap(TextLayout.blocks(from: chars([("•", "Symbol", false, false),
                                                                  (" Keep the unit clean and tidy", "TimesNewRomanPSMT", false, true)]),
                                                    page: 0).first)
        XCTAssertTrue(block.fontName.lowercased().contains("times"), block.fontName)
    }

    func testABoldLeadInDoesntMakeTheParagraphBold() throws {
        let block = try XCTUnwrap(TextLayout.blocks(from: chars([("Note:", "Helvetica-Bold", true, false),
                                                                  (" the tenant pays for water and power", "Helvetica", false, false)]),
                                                    page: 0).first)
        XCTAssertFalse(block.fontName.lowercased().contains("bold"), block.fontName)
    }
}
