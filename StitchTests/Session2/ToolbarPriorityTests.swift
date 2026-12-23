import PDFKit
import XCTest
@testable import Stitch

/// Found by using the app (goal session 2): in a window under about 800 points wide the toolbar put
/// Save Copy, its last item, into the » menu first, while zoom (also ⌘− ⌘+ and pinch) stayed.
@MainActor
final class ToolbarPriorityTests: XCTestCase {
    var fx: Fixtures!
    private var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    func testSaveCopyAndSignOutlastZoomAndDate() throws {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchToolbarPriorityTests")!)
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        let c = DocumentWindowController(session: try EditSession(original: fx.textPDF("Doc.pdf", pages: 1, label: "Doc"),
                                                                  password: nil),
                                         prefs: prefs, documents: documents)
        defer { c.close() }
        let items = try XCTUnwrap(c.window?.toolbar?.items)
        func priority(_ id: String) throws -> NSToolbarItem.VisibilityPriority {
            try XCTUnwrap(items.first { $0.itemIdentifier.rawValue == id }, id).visibilityPriority
        }
        XCTAssertGreaterThan(try priority("save").rawValue, try priority("zoom").rawValue)
        XCTAssertGreaterThan(try priority("sign").rawValue, try priority("date").rawValue)
        XCTAssertEqual(try priority("save"), .high)
    }
}

/// Found by using the app: VoiceOver read the toolbar's icon-only buttons by their symbols' names ("Left and
/// right arrows" for Fit Width).
@MainActor
final class ToolbarAccessibilityTests: XCTestCase {
    func testIconButtonsAreReadByName() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchToolbarAccessibilityTests")!)
        let documents = DocumentController(model: AppModel(prefs: prefs))
        let c = DocumentWindowController(session: try EditSession(original: fx.textPDF("Doc.pdf", pages: 1, label: "Doc"),
                                                                  password: nil),
                                         prefs: prefs, documents: documents)
        defer { c.close() }
        let items = try XCTUnwrap(c.window?.toolbar?.items)
        let zoom = try XCTUnwrap(items.first { $0.itemIdentifier.rawValue == "zoom" } as? NSToolbarItemGroup)
        XCTAssertEqual(zoom.subitems.compactMap { $0.image?.accessibilityDescription }, ["Zoom Out", "Zoom In", "Fit Width"])
        let undo = try XCTUnwrap(items.first { $0.itemIdentifier.rawValue == "undo" } as? NSToolbarItemGroup)
        XCTAssertEqual(undo.subitems.compactMap { $0.image?.accessibilityDescription }, ["Undo", "Redo"])
        XCTAssertEqual(items.first { $0.itemIdentifier.rawValue == "search" }?.image?.accessibilityDescription, "Search")
        withExtendedLifetime(documents) {}
    }
}
