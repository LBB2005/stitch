import AppKit
import SwiftUI
import XCTest
@testable import Stitch

/// M13: the filename field takes focus as soon as files are added and stays mid-edit, and `FileNameField`
/// only copies the model's name into it when it isn't being edited. So a name the model changes (more files
/// dropped, Save to…) never reaches the field, and the next keystroke sends the stale text back.
@MainActor
final class BugScanM13Tests: XCTestCase {
    var fx: Fixtures!
    var prefs: Preferences!

    override func setUpWithError() throws {
        fx = try Fixtures()
        let defaults = UserDefaults(suiteName: "StitchBugScanM13Tests")!
        defaults.removePersistentDomain(forName: "StitchBugScanM13Tests")
        prefs = Preferences(defaults: defaults)
        prefs.saveFolder = fx.url("Saved")
        try FileManager.default.createDirectory(at: prefs.saveFolder, withIntermediateDirectories: true)
    }
    override func tearDown() { fx.cleanUp() }

    /// Lets SwiftUI push the model's changes into the hosted views.
    private func settle(_ host: NSView) async throws {
        for _ in 0..<5 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(40))
        }
    }

    private func textField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        for sub in view.subviews { if let field = textField(in: sub) { return field } }
        return nil
    }

    /// The real name block (as Home and Arrange show it) in a window, with the field focused the way adding files
    /// focuses it.
    private func focusedField(_ model: AppModel) async throws -> (NSWindow, NSView, NSTextField) {
        let host = NSHostingView(rootView: OutputNameBlock().environment(model).environment(prefs))
        host.frame = NSRect(x: 0, y: 0, width: PanelController.width, height: 120)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        try await settle(host)
        let field = try XCTUnwrap(textField(in: host), "fixture: no file name field")
        XCTAssertTrue(window.makeFirstResponder(field), "fixture: the field didn't take focus")
        XCTAssertNotNil(field.currentEditor(), "fixture: the field isn't being edited")
        return (window, host, field)
    }

    private func type(_ text: String, into field: NSTextField) throws {
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView, "fixture: no field editor")
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    /// Drop Lecture 1–2, then Lecture 3: the suggested name changes, and the focused field must show it.
    func testDroppingMoreFilesUpdatesTheFocusedField() async throws {
        let model = AppModel(prefs: prefs)
        model.add([fx.textPDF("Lecture 1.pdf", pages: 1, label: "L1"), fx.textPDF("Lecture 2.pdf", pages: 1, label: "L2")])
        let (window, host, field) = try await focusedField(model)
        defer { window.close() }
        let before = model.outputName
        XCTAssertEqual(field.stringValue, before, "fixture: the field didn't start with the suggested name")

        model.add([fx.textPDF("Lecture 3.pdf", pages: 1, label: "L3")])
        try await settle(host)
        XCTAssertNotEqual(model.outputName, before, "fixture: adding Lecture 3 didn't change the suggested name")

        XCTAssertEqual(field.stringValue, model.outputName,
                       "the field shows \"\(field.stringValue)\" while Stitch will save as \"\(model.outputName)\"")
    }

    /// Save to… picks "Final.pdf" (it calls `setName`) while the field is focused: the field must show it, and
    /// typing afterwards must edit "Final.pdf", not send the old name back.
    func testANameChosenElsewhereReachesTheFieldAndSurvivesTyping() async throws {
        let model = AppModel(prefs: prefs)
        model.add([fx.textPDF("Lecture 1.pdf", pages: 1, label: "L1"), fx.textPDF("Lecture 2.pdf", pages: 1, label: "L2")])
        let (window, host, field) = try await focusedField(model)
        defer { window.close() }

        model.setName("Final.pdf")
        try await settle(host)
        XCTAssertEqual(field.stringValue, "Final.pdf", "the field still shows the old name after Save to…")

        try type("x", into: field)
        try await settle(host)
        XCTAssertTrue(model.outputName.hasPrefix("Final"),
                      "typing one letter undid the Save to… name: Stitch will save as \"\(model.outputName)\"")
    }
}
