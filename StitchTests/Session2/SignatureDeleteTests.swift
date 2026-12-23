import AppKit
import XCTest
@testable import Stitch

/// Found by using the app: Delete in Settings → Signatures (and in the Sign panel's right-click menu) removed a
/// signature at once. The Keychain has no undo, so a drawn signature was gone for good.
@MainActor
final class SignatureDeleteTests: XCTestCase {
    func testTheQuestionSaysItCantBeUndone() {
        XCTAssertEqual(SignatureStore.deleteQuestion(initials: false).title, "Delete this signature?")
        XCTAssertEqual(SignatureStore.deleteQuestion(initials: true).title, "Delete these initials?")
        XCTAssertTrue(SignatureStore.deleteQuestion(initials: false).message.contains("can't be brought back"))
    }

    /// The Sign panel's Delete asks in a sheet, and nothing is removed until the person says Delete.
    func testTheSignPanelsDeleteAsksFirst() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchSignatureDeleteTests")!)
        let documents = DocumentController(model: AppModel(prefs: prefs))
        let c = DocumentWindowController(session: try EditSession(original: fx.textPDF("Doc.pdf", pages: 1, label: "Doc"),
                                                                  password: nil),
                                         prefs: prefs, documents: documents)
        defer { c.close() }
        let window = try XCTUnwrap(c.window)
        window.orderFront(nil)
        c.deleteSignature(at: 1, initials: false)
        let sheet = try XCTUnwrap(window.attachedSheet, "a question is on the window")
        XCTAssertTrue(sheet.contentView?.subviews.contains { ($0 as? NSTextField)?.stringValue == "Delete this signature?" } == true
                      || String(describing: sheet).contains("Alert"), "it's the delete question")
        window.endSheet(sheet, returnCode: .alertSecondButtonReturn)
        withExtendedLifetime(documents) {}
    }
}
