import AppKit
import XCTest
@testable import Stitch

/// L4: in ⌘K, every rebuild of the rows (Spotlight answering a moment after you type) put the highlight back
/// on the first row, so arrowing down and pressing Return could run a different item.
@MainActor
final class CommandBarSelectionTests: XCTestCase {
    private var documents: DocumentController!

    override func setUp() {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchCommandBarSelectionTests")!)
        documents = DocumentController(model: AppModel(prefs: prefs))
    }

    func testResultsArrivingKeepTheHighlightedRow() throws {
        let model = CommandBarModel(documents: documents, window: NSWindow())
        defer { model.stop() }
        model.query = "s"
        try XCTSkipUnless(model.items.count >= 3, "needs a few matching actions")
        XCTAssertEqual(model.selection, 0, "a new query starts at its best match")
        model.moveSelection(2)
        let chosen = model.items[model.selection].id
        model.update()   // what Spotlight's results do
        XCTAssertEqual(model.items[model.selection].id, chosen)
    }

    func testANewQueryStartsAtTheTop() throws {
        let model = CommandBarModel(documents: documents, window: NSWindow())
        defer { model.stop() }
        model.query = "s"
        try XCTSkipUnless(model.items.count >= 2, "needs a few matching actions")
        model.moveSelection(1)
        model.query = "se"
        XCTAssertEqual(model.selection, 0)
    }
}
