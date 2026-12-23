import PDFKit
import XCTest
@testable import Stitch

/// Found by using the app: typing on past a match ("Outlook" → "Outlook ") said "No matches", but the page
/// kept the old match selected and in view, so it showed a match the list said wasn't there.
@MainActor
final class FindSelectionTests: XCTestCase {
    func testNoMatchesClearsTheLastMatchOnThePage() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchFindSelectionTests")!)
        let documents = DocumentController(model: AppModel(prefs: prefs))
        let c = DocumentWindowController(session: try EditSession(original: fx.textPDF("Plan.pdf", pages: 2, label: "Outlook"),
                                                                  password: nil),
                                         prefs: prefs, documents: documents)
        defer { c.close() }
        c.ui.find.query = "Outlook"
        c.refreshFind()
        XCTAssertFalse(c.ui.find.results.isEmpty)
        XCTAssertNotNil(c.pdfView.currentSelection, "the first match is selected")

        c.ui.find.query = "Outlook zzz"
        c.refreshFind()
        XCTAssertTrue(c.ui.find.results.isEmpty)
        XCTAssertNil(c.pdfView.currentSelection, "the old match is no longer shown as found")
        withExtendedLifetime(documents) {}
    }

    func testAPersonsOwnSelectionIsLeftAlone() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchFindSelectionTests")!)
        let documents = DocumentController(model: AppModel(prefs: prefs))
        let c = DocumentWindowController(session: try EditSession(original: fx.textPDF("Plan.pdf", pages: 1, label: "Outlook"),
                                                                  password: nil),
                                         prefs: prefs, documents: documents)
        defer { c.close() }
        let page = try XCTUnwrap(c.pdfView.document?.page(at: 0))
        let own = try XCTUnwrap(page.selection(for: page.bounds(for: .mediaBox)))
        c.pdfView.setCurrentSelection(own, animate: false)
        c.ui.find.query = "zzz"
        c.refreshFind()
        XCTAssertNotNil(c.pdfView.currentSelection, "a search that never matched doesn't clear what they selected")
        withExtendedLifetime(documents) {}
    }
}
