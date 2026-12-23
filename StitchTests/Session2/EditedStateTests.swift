import PDFKit
import XCTest
@testable import Stitch

/// L2: "Edited" counted every change, undo included, so undoing back to the saved state still showed
/// "Edited" and Close offered to save an unchanged copy. It now follows History's position.
@MainActor
final class EditedStateTests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func session() throws -> EditSession {
        let s = try EditSession(original: fx.textPDF("Doc.pdf", pages: 2, label: "Doc"), password: nil)
        s.undoManager.groupsByEvent = false
        return s
    }

    private func step(_ s: EditSession, _ body: () -> Void) {
        s.undoManager.beginUndoGrouping()
        body()
        s.undoManager.endUndoGrouping()
    }

    private func note(_ text: String) -> Overlay {
        Overlay(page: 0, rect: CGRect(x: 100, y: 300, width: 120, height: 24), rotation: 0, kind: .text(TextBox(text: text)))
    }

    private func edited(_ s: EditSession) -> Bool { s.hasUnsavedChanges(currentForm: [:]) }

    func testUndoingBackToTheOriginalIsNotEdited() throws {
        let s = try session()
        defer { s.close() }
        XCTAssertFalse(edited(s))
        step(s) { s.add(note("One"), actionName: "Text Box") }
        step(s) { s.add(note("Two"), actionName: "Text Box") }
        XCTAssertTrue(edited(s))
        s.undoManager.undo()
        XCTAssertTrue(edited(s))
        s.undoManager.undo()
        XCTAssertFalse(edited(s), "back at the original")
        s.undoManager.redo()
        XCTAssertTrue(edited(s))
    }

    func testUndoingBackToTheSavedCopyIsNotEdited() throws {
        let s = try session()
        defer { s.close() }
        step(s) { s.add(note("One"), actionName: "Text Box") }
        s.didSave(to: fx.url("Doc (signed).pdf"))
        XCTAssertFalse(edited(s))
        step(s) { s.add(note("Two"), actionName: "Text Box") }
        XCTAssertTrue(edited(s))
        s.undoManager.undo()
        XCTAssertFalse(edited(s), "back at what was saved")
        s.undoManager.undo()
        XCTAssertTrue(edited(s), "before what was saved is a change too")
    }

    func testAChangeAfterUndoingIsEditedEvenAtTheSameCount() throws {
        let s = try session()
        defer { s.close() }
        step(s) { s.add(note("One"), actionName: "Text Box") }
        s.didSave(to: fx.url("Doc (signed).pdf"))
        s.undoManager.undo()
        step(s) { s.add(note("Different"), actionName: "Text Box") }
        XCTAssertTrue(edited(s), "one change since the save, but not the saved one")
    }

    func testHistoryChangesAreReported() throws {
        let s = try session()
        defer { s.close() }
        var calls = 0
        s.onHistoryChanged = { calls += 1 }
        step(s) { s.add(note("One"), actionName: "Text Box") }
        XCTAssertGreaterThan(calls, 0)
        let afterAdd = calls
        s.undoManager.undo()
        XCTAssertGreaterThan(calls, afterAdd, "undo moves History, and the window hears of it")
    }
}

/// History's badge said "Saved" for a PDF just opened (or undone back to the original) that was never saved.
final class HistoryBadgeTests: XCTestCase {
    func testBadge() {
        XCTAssertEqual(HistoryPanel.badge(dirty: false, savedCopy: false), "No changes")
        XCTAssertEqual(HistoryPanel.badge(dirty: true, savedCopy: false), "Not saved")
        XCTAssertEqual(HistoryPanel.badge(dirty: false, savedCopy: true), "Saved")
        XCTAssertEqual(HistoryPanel.badge(dirty: true, savedCopy: true), "Not saved")
    }
}
