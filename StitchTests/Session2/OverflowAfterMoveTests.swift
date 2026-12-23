import PDFKit
import XCTest
@testable import Stitch

/// The "new text now overlaps other content" warning compared where paragraphs started, not where they were
/// moved: it warned about a paragraph moved out of the way, and said nothing about one moved underneath.
@MainActor
final class OverflowAfterMoveTests: XCTestCase {
    private var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func session(secondAt y: CGFloat) throws -> EditSession {
        let url = fx.url("Two.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw("The first paragraph sits up here", in: ctx, at: CGPoint(x: 72, y: 700), size: 12)
        fx.draw("The second paragraph sits elsewhere", in: ctx, at: CGPoint(x: 72, y: y), size: 12)
        ctx.endPDFPage()
        ctx.closePDF()
        return try EditSession(original: url, password: nil)
    }

    private let long = Array(repeating: "This sentence makes the first paragraph much longer than it was.", count: 6)
        .joined(separator: " ")

    private func second(_ session: EditSession) throws -> PageItem {
        try XCTUnwrap(session.items(onPage: 0).first { $0.text.contains("second") })
    }

    func testNoWarningWhenTheOtherParagraphWasMovedAway() throws {
        let session = try session(secondAt: 640)
        defer { session.close() }
        var warnings = 0
        session.onOverflow = { warnings += 1 }
        // Display space runs y down: moving the second paragraph 500 points further down the page.
        session.move(try second(session), by: CGSize(width: 0, height: 500))
        let first = try XCTUnwrap(session.blocks(onPage: 0).min { $0.rect.minY < $1.rect.minY })
        session.commitText(long, for: first, editing: nil)
        XCTAssertEqual(warnings, 0, "the second paragraph isn't there any more")
    }

    func testWarnsWhenAParagraphWasMovedUnderneath() throws {
        let session = try session(secondAt: 300)
        defer { session.close() }
        var warnings = 0
        session.onOverflow = { warnings += 1 }
        // Up from 300 to just under the first paragraph (700 − 60).
        session.move(try second(session), by: CGSize(width: 0, height: -340))
        let first = try XCTUnwrap(session.blocks(onPage: 0).min { $0.rect.minY < $1.rect.minY })
        session.commitText(long, for: first, editing: nil)
        XCTAssertEqual(warnings, 1, "the first paragraph now runs over the one moved under it")
    }

    func testAMovedParagraphIsCheckedWhereItNowIs() throws {
        let session = try session(secondAt: 300)
        defer { session.close() }
        var warnings = 0
        session.onOverflow = { warnings += 1 }
        let firstItem = try XCTUnwrap(session.items(onPage: 0).first { $0.text.contains("first") })
        // The first paragraph moved down to just above the second (300 + 60 in user space).
        session.move(firstItem, by: CGSize(width: 0, height: 340))
        let first = try XCTUnwrap(session.blocks(onPage: 0).min { $0.rect.minY < $1.rect.minY })
        session.commitText(long, for: first, editing: nil)
        XCTAssertEqual(warnings, 1, "where it was moved, it runs over the second paragraph")
    }
}
