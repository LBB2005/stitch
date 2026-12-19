import PDFKit
import XCTest
@testable import Stitch

/// H1: `EditSession.didSave` recorded the change count when the save *finished*, so anything changed while
/// Save Copy was running was marked as saved: "Edited" cleared, and Quit or Close dropped it without asking.
@MainActor
final class BugScanH1Tests: XCTestCase {
    var fx: Fixtures!
    /// Keeps the window's `DocumentController` alive (the controller holds it weakly).
    private var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func window(_ url: URL) throws -> DocumentWindowController {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchBugScanH1Tests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        let session = try EditSession(original: url, password: nil)
        session.undoManager.groupsByEvent = false
        return DocumentWindowController(session: session, prefs: prefs, documents: documents)
    }

    private func note(page: Int, _ text: String) -> Overlay {
        Overlay(page: page, rect: CGRect(x: 100, y: 300, width: 160, height: 24), rotation: 0,
                kind: .text(TextBox(text: text)))
    }

    private func add(_ c: DocumentWindowController, _ overlay: Overlay) {
        c.session.undoManager.beginUndoGrouping()
        c.session.add(overlay, actionName: "Text Box")
        c.session.undoManager.endUndoGrouping()
        c.refreshDirty()
    }

    /// ⌘S starts the copy in the background; the person adds a text box before it finishes. That text box is
    /// not in the copy, so the document must still count as unsaved.
    func testChangeMadeWhileSavingStaysUnsaved() async throws {
        let c = try window(fx.textPDF("Big.pdf", pages: 3, label: "Big"))
        defer { c.close() }
        add(c, note(page: 0, "Before Save"))
        XCTAssertTrue(c.needsSaving)

        let saved = expectation(description: "save finished")
        var ok = false
        c.saveCopy { ok = $0; saved.fulfill() }
        // Still on the main actor, before the save's task can resume: the save is in flight.
        XCTAssertTrue(c.ui.isSaving, "the save runs in the background")
        add(c, note(page: 1, "During Save"))
        await fulfillment(of: [saved], timeout: 60)
        XCTAssertTrue(ok)

        let copy = try XCTUnwrap(c.session.savedCopy)
        let text = try XCTUnwrap(PDFDocument(url: copy)?.string)
        XCTAssertTrue(text.contains("Before Save"))
        XCTAssertFalse(text.contains("During Save"), "the copy was built from the request taken at ⌘S")

        XCTAssertTrue(c.needsSaving, "the text box added during the save isn't in the copy, so it's still unsaved")
        XCTAssertTrue(c.ui.isDirty)

        // Saving again takes it in and the document is clean.
        let again = expectation(description: "second save")
        c.saveCopy { _ in again.fulfill() }
        await fulfillment(of: [again], timeout: 60)
        XCTAssertFalse(c.needsSaving)
    }
}
