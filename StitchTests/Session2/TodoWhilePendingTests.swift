import PDFKit
import XCTest
@testable import Stitch

/// To-Do rebuilt between a page change and its new pages appearing read the session's new page order against
/// the viewer's old pages: deleting a blank first page put the second page's "Sign here" on the deleted page.
@MainActor
final class TodoWhilePendingTests: XCTestCase {
    var fx: Fixtures!
    var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    func testToDoWaitsForTheNewPagesBeforeRenumbering() async throws {
        let url = fx.url("Lease.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw("Cover page", in: ctx, at: CGPoint(x: 72, y: 700), size: 12)
        ctx.endPDFPage()
        ctx.beginPDFPage(nil)
        fx.draw("Tenant signature: ______________________", in: ctx, at: CGPoint(x: 72, y: 200), size: 12)
        ctx.endPDFPage()
        ctx.closePDF()
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchTodoWhilePendingTests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        let c = DocumentWindowController(session: try EditSession(original: url, password: nil), prefs: prefs, documents: documents)
        defer { c.close() }
        for i in 0..<2 { _ = c.session.readableBlocks(onPage: i) }
        c.refreshTodo()
        XCTAssertEqual(c.ui.todo.map(\.page), [1], "the signature line is on page 2")

        c.deletePages([c.session.plan.slots[0].id])
        XCTAssertTrue(c.pagesPending)
        c.refreshTodo()
        XCTAssertFalse(c.ui.todo.contains { $0.page == 0 && c.pagesPending },
                       "while the old pages are still shown, page 1 is the cover, not the signature page")

        let deadline = Date().addingTimeInterval(10)
        while c.pagesPending, Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(c.pagesPending)
        XCTAssertEqual(c.ui.todo.map(\.page), [0], "after the swap, the signature page is page 1")
    }
}
