import AppKit
import PDFKit
import XCTest
@testable import Stitch

/// Right-clicking selected text in the PDF offers "Explain with Ask AI", which opens the panel and asks about
/// that text. Nothing is offered (or sent) without a selection.
@MainActor
final class ExplainMenuTests: XCTestCase {
    var fx: Fixtures!
    private var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func window(_ url: URL) throws -> DocumentWindowController {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchExplainMenuTests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        return DocumentWindowController(session: try EditSession(original: url, password: nil), prefs: prefs, documents: documents)
    }

    private func rightClick(in view: NSView) -> NSEvent {
        NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 100, y: 100), modifierFlags: [],
                           timestamp: 0, windowNumber: view.window?.windowNumber ?? 0, context: nil,
                           eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    func testSelectedTextOffersExplain() throws {
        let c = try window(fx.textPDF("Lease.pdf", pages: 1, label: "The tenant pays rent"))
        defer { c.close() }
        let doc = try XCTUnwrap(c.pdfView.document)
        c.pdfView.setCurrentSelection(doc.findString("tenant", withOptions: []).first, animate: false)
        let menu = try XCTUnwrap(c.pdfView.menu(for: rightClick(in: c.pdfView)))
        let item = try XCTUnwrap(menu.items.first { $0.title == "Explain with Ask AI" }, menu.items.map(\.title).description)
        XCTAssertEqual(menu.items.firstIndex(of: item), 0, "it comes first")

        var explained = false
        c.pdfView.onExplainSelection = { explained = true }
        menu.performActionForItem(at: 0)
        XCTAssertTrue(explained)
    }

    func testNoSelectionOffersNothing() throws {
        let c = try window(fx.textPDF("Lease.pdf", pages: 1, label: "The tenant pays rent"))
        defer { c.close() }
        c.pdfView.setCurrentSelection(nil, animate: false)
        let titles = c.pdfView.menu(for: rightClick(in: c.pdfView))?.items.map(\.title) ?? []
        XCTAssertFalse(titles.contains("Explain with Ask AI"), titles.description)
    }
}
