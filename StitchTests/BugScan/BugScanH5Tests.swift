import PDFKit
import XCTest
@testable import Stitch

/// H5: each rebuild reported only its own pages, and a superseded one never reached the viewer, so the pages an
/// earlier, superseded rebuild changed kept showing stale text (two quick edits, or History walking back
/// through several undos).
@MainActor
final class BugScanH5Tests: XCTestCase {
    var fx: Fixtures!
    /// Keeps the window's `DocumentController` alive (the controller holds it weakly).
    private var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func window(_ url: URL) throws -> DocumentWindowController {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchBugScanH5Tests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        let session = try EditSession(original: url, password: nil)
        session.undoManager.groupsByEvent = false
        return DocumentWindowController(session: session, prefs: prefs, documents: documents)
    }

    /// Wraps the window's own handler, so the viewer still swaps pages, and counts what reached it.
    private var delivered: [Set<Int>] = []
    private var waiting: XCTestExpectation?
    private func watch(_ c: DocumentWindowController) {
        let own = c.session.onWorkingCopyChanged
        c.session.onWorkingCopyChanged = { [weak self] url, pages in
            own?(url, pages)
            self?.delivered.append(pages)
            self?.waiting?.fulfill()
        }
    }

    private func nextDelivery() async {
        let e = expectation(description: "working copy reached the viewer")
        waiting = e
        await fulfillment(of: [e], timeout: 60)
        waiting = nil
    }

    private func edit(_ c: DocumentWindowController, page: Int, to text: String) throws {
        let block = try XCTUnwrap(c.session.blocks(onPage: page).first, "page \(page + 1) has a text block")
        c.session.undoManager.beginUndoGrouping()
        c.session.commitText(text, for: block, editing: nil)
        c.session.undoManager.endUndoGrouping()
    }

    /// What the viewer shows on a page, without spaces (PDFKit may read gaps in stamped text as spaces).
    private func shown(_ c: DocumentWindowController, page: Int) -> String {
        (c.pdfView.document?.page(at: page)?.string ?? "").filter { !$0.isWhitespace }
    }

    /// Edit page 1, then page 3 before the first rebuild can finish: the first rebuild is superseded, and the
    /// viewer must still get page 1's new text.
    func testQuickSecondEditStillRefreshesTheFirstPage() async throws {
        let c = try window(fx.textPDF("Three.pdf", pages: 3, label: "Doc"))
        defer { c.close() }
        watch(c)

        try edit(c, page: 0, to: "First change")
        try edit(c, page: 2, to: "Third change")
        // Both rebuilds were started in this main-actor turn; only the second can reach the viewer.
        await nextDelivery()

        XCTAssertEqual(delivered.count, 1, "the superseded rebuild never reaches the viewer")
        XCTAssertEqual(delivered.last, [0, 2], "the winning rebuild swaps every page changed since the last copy")
        XCTAssertTrue(shown(c, page: 0).contains("Firstchange"),
                      "page 1 still shows stale text: \(shown(c, page: 0))")
        XCTAssertTrue(shown(c, page: 2).contains("Thirdchange"), "page 3: \(shown(c, page: 2))")
        XCTAssertTrue(shown(c, page: 1).contains("Docpage2"))
    }

    /// Reverting through History runs several undos in a row; every undo but the last is superseded. Each
    /// page they touched must go back to its original text in the viewer.
    func testWalkingHistoryBackRefreshesEveryUndoneEditsPage() async throws {
        let c = try window(fx.textPDF("Three.pdf", pages: 3, label: "Doc"))
        defer { c.close() }
        watch(c)

        try edit(c, page: 0, to: "First change")
        await nextDelivery()
        try edit(c, page: 2, to: "Third change")
        await nextDelivery()
        XCTAssertTrue(shown(c, page: 0).contains("Firstchange"))
        XCTAssertTrue(shown(c, page: 2).contains("Thirdchange"))
        XCTAssertEqual(c.session.history.cursor, 2)

        delivered = []
        c.goToHistory(0)
        XCTAssertEqual(c.session.history.cursor, 0, "both edits were undone")
        await nextDelivery()

        XCTAssertEqual(delivered.count, 1)
        XCTAssertEqual(delivered.last, [0, 2])
        XCTAssertTrue(shown(c, page: 0).contains("Docpage1"),
                      "page 1 still shows the undone text: \(shown(c, page: 0))")
        XCTAssertFalse(shown(c, page: 0).contains("Firstchange"))
        XCTAssertTrue(shown(c, page: 2).contains("Docpage3"), "page 3: \(shown(c, page: 2))")
        XCTAssertFalse(shown(c, page: 2).contains("Thirdchange"))
    }
}
