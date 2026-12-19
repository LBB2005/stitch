import PDFKit
import XCTest
@testable import Stitch

/// M11: opening a document read every page's text with MuPDF (up to 200 pages) on the main thread, inside
/// `DocumentWindowController.init` → `refreshTodo`, so a long PDF froze the window for seconds. The text should
/// be read in the background and To-Do refreshed when it arrives.
@MainActor
final class BugScanM11Tests: XCTestCase {
    var fx: Fixtures!
    /// Keeps the window's `DocumentController` alive (the controller holds it weakly).
    private var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func window(_ url: URL) throws -> DocumentWindowController {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchBugScanM11Tests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        let session = try EditSession(original: url, password: nil)
        return DocumentWindowController(session: session, prefs: prefs, documents: documents)
    }

    /// `pages` pages, each with a "Signature: ________" line (one To-Do signature spot per page).
    private func longPDF(pages: Int) -> URL {
        let url = fx.url("Long.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        for i in 0..<pages {
            ctx.beginPDFPage(nil)
            fx.draw("Page \(i + 1) of the agreement.", in: ctx, at: CGPoint(x: 72, y: 700), size: 12)
            fx.draw("Signature: ________", in: ctx, at: CGPoint(x: 72, y: 300), size: 14)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    private func signatureSpots(_ c: DocumentWindowController) -> Set<Int> {
        Set(c.ui.todo.filter { $0.kind == .signature }.map(\.page))
    }

    func testOpeningDoesNotReadEveryPageOnTheMainThread() throws {
        let pages = 12
        let c = try window(longPDF(pages: pages))
        defer { c.close() }

        // `init` returned on the main thread: at most the page on screen may have been read there.
        let atOpen = signatureSpots(c)
        XCTAssertLessThanOrEqual(atOpen.count, 1,
                                 "opening read \(atOpen.count) pages' text on the main thread: spots on \(atOpen.sorted())")

        // The rest arrives from the background read, and To-Do refreshes itself.
        let deadline = Date().addingTimeInterval(20)
        while signatureSpots(c).count < pages, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertEqual(signatureSpots(c), Set(0..<pages), "To-Do after the background read: \(c.ui.todo)")
    }
}
