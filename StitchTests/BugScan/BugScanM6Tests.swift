import PDFKit
import XCTest
@testable import Stitch

/// M6: after Replace, Find kept the same result index, so when the replacement contains the search term
/// ("fee" → "fees") the next Replace hit the text it had just inserted: "fees" → "feess" → "feesss", and the
/// cursor never moved on to the next match.
@MainActor
final class BugScanM6Tests: XCTestCase {
    var fx: Fixtures!
    /// Keeps the window's `DocumentController` alive (the controller holds it weakly).
    private var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func window(_ url: URL) throws -> DocumentWindowController {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchBugScanM6Tests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        let session = try EditSession(original: url, password: nil)
        return DocumentWindowController(session: session, prefs: prefs, documents: documents)
    }

    private func onePage(_ name: String, _ text: String) -> URL {
        let url = fx.url(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw(text, in: ctx, at: CGPoint(x: 72, y: 600), size: 14)
        ctx.endPDFPage()
        ctx.closePDF()
        return url
    }

    /// Wraps the window's own handler (which swaps the pages in and re-runs Find), and waits for it.
    private var waiting: XCTestExpectation?
    private func watch(_ c: DocumentWindowController) {
        let own = c.session.onWorkingCopyChanged
        c.session.onWorkingCopyChanged = { [weak self] url, pages in
            own?(url, pages)
            self?.waiting?.fulfill()
        }
    }

    private func replaceAndWait(_ c: DocumentWindowController) async {
        let e = expectation(description: "working copy reached the viewer")
        waiting = e
        c.replaceCurrent()
        await fulfillment(of: [e], timeout: 60)
        waiting = nil
    }

    /// Find "fee", replace with "fees", press Replace twice: both fees become "fees" once each.
    func testReplaceMovesPastTheTextItInserted() async throws {
        let c = try window(onePage("Fees.pdf", "Pay the fee today or a late fee applies"))
        defer { c.close() }
        watch(c)
        c.ui.find.query = "fee"
        c.ui.find.replacement = "fees"
        c.refreshFind()
        XCTAssertEqual(c.ui.find.results.count, 2, "two matches to start with")
        XCTAssertEqual(c.ui.find.current, 0)

        await replaceAndWait(c)
        let afterOne = c.session.textEdits.first?.text ?? ""
        XCTAssertEqual(afterOne, "Pay the fees today or a late fee applies")
        XCTAssertEqual(c.ui.find.current, 1,
                       "the cursor moves on to the next match, not the inserted \"fees\" (results: \(c.ui.find.results.map(\.match)))")

        await replaceAndWait(c)
        let afterTwo = c.session.textEdits.first?.text ?? ""
        XCTAssertEqual(afterTwo, "Pay the fees today or a late fees applies",
                       "the second Replace changes the second fee")
        XCTAssertFalse(afterTwo.contains("feess"), "re-replaced the inserted text: \(afterTwo)")
    }
}
