import PDFKit
import XCTest
@testable import Stitch

/// Replace All on a duplicated page counted each copy's matches: both copies show one page of the original,
/// so the text is replaced once, but the toast and History said twice as many.
@MainActor
final class ReplaceDuplicatedPageTests: XCTestCase {
    var fx: Fixtures!
    var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    func testReplaceAllCountsAPageOnceHoweverManyCopiesShowIt() async throws {
        let url = fx.url("Rent.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw("The tenant and the tenant's tenant", in: ctx, at: CGPoint(x: 72, y: 700), size: 12)
        ctx.endPDFPage()
        ctx.closePDF()
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchReplaceDuplicatedPageTests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        let c = DocumentWindowController(session: try EditSession(original: url, password: nil), prefs: prefs, documents: documents)
        defer { c.close() }
        c.duplicatePages([c.session.plan.slots[0].id])
        let deadline = Date().addingTimeInterval(10)
        while c.pagesPending, Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(c.pagesPending)
        XCTAssertEqual(c.pdfView.document?.pageCount, 2)

        c.ui.find.query = "tenant"
        c.ui.find.replacement = "renter"
        c.refreshFind()
        XCTAssertEqual(c.ui.find.results.count, 6, "3 on each copy")
        c.replaceAll()
        XCTAssertEqual(c.ui.toast?.text, "Replaced 3 matches")
        XCTAssertEqual(c.session.textEdits.count, 1)
        XCTAssertEqual(c.session.textEdits.first?.text, "The renter and the renter's renter")
    }
}
