import AppKit
import XCTest
@testable import Stitch

/// L1: ⌘S then ⌘W asked "Save a copy of your changes?" while the copy was still being written, and Don't Save
/// tore the tab down, deleting the work folder the save was reading from. A close during a save now waits for
/// the save to finish, then closes (or asks, if something is still unsaved).
@MainActor
final class CloseWhileSavingTests: XCTestCase {
    func testClosingDuringASaveWaitsForItThenCloses() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchCloseWhileSavingTests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        let c = DocumentWindowController(session: try EditSession(original: fx.textPDF("Doc.pdf", pages: 2, label: "Doc"),
                                                                  password: nil),
                                         prefs: prefs, documents: documents)
        let window = try XCTUnwrap(c.window)
        window.orderFront(nil)
        c.session.add(Overlay(page: 0, rect: CGRect(x: 100, y: 300, width: 160, height: 24), rotation: 0,
                              kind: .text(TextBox(text: "Signed off"))), actionName: "Text Box")
        c.saveCopy()
        XCTAssertTrue(c.ui.isSaving)

        XCTAssertFalse(c.windowShouldClose(window), "it doesn't close under the save")
        XCTAssertNil(window.attachedSheet, "and doesn't ask about changes the save is writing")

        let deadline = Date().addingTimeInterval(10)
        while (c.ui.isSaving || window.isVisible), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertFalse(c.ui.isSaving)
        XCTAssertNil(window.attachedSheet)
        XCTAssertFalse(window.isVisible, "once the copy is written, the tab closes")
        let saved = try FileManager.default.contentsOfDirectory(at: fx.dir, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent != "Doc.pdf" && $0.pathExtension == "pdf" }
        XCTAssertEqual(saved.count, 1, "the copy was written")
        withExtendedLifetime(documents) {}
    }
}
