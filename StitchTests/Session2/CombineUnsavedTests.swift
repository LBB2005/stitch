import XCTest
@testable import Stitch

/// L11: after one Save Copy and more edits, Combine's "Add this PDF" added the older saved copy and only warned
/// (in a tooltip) when nothing had been saved yet. It now says so, on the panel, whenever the tab has changes.
final class CombineUnsavedTests: XCTestCase {
    func testWarnsWheneverTheTabHasUnsavedChanges() {
        XCTAssertNil(CombinePanel.unsavedNote(savedCopy: false, dirty: false))
        XCTAssertNil(CombinePanel.unsavedNote(savedCopy: true, dirty: false))
        XCTAssertEqual(CombinePanel.unsavedNote(savedCopy: false, dirty: true)?.hasPrefix("Adds the original"), true)
        let afterSave = CombinePanel.unsavedNote(savedCopy: true, dirty: true)
        XCTAssertNotNil(afterSave, "a saved copy older than the edits is warned about too")
        XCTAssertEqual(afterSave?.contains("saved last"), true)
    }
}
