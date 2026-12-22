import PDFKit
import XCTest
@testable import Stitch

/// M2: Save Copy (`SaveCopy.render`) and the working-copy rebuild opened the original from its path on disk, not the
/// byte copy (`working-0.pdf`) taken when the tab opened. Moving or deleting the original made Save and every rebuild
/// fail; another app overwriting it made Save apply the edits to content that was never on screen.
@MainActor
final class BugScanM2Tests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func session(_ label: String, pages: Int = 3) throws -> EditSession {
        let session = try EditSession(original: fx.textPDF("\(label).pdf", pages: pages, label: label), password: nil)
        session.undoManager.groupsByEvent = false
        return session
    }

    private func edit(_ s: EditSession, page: Int, _ text: String) throws {
        let block = try XCTUnwrap(s.blocks(onPage: page).first, "page \(page) has text to edit")
        s.undoManager.beginUndoGrouping()
        s.commitText(text, for: block, editing: nil)
        s.undoManager.endUndoGrouping()
    }

    private func texts(_ url: URL) -> [String] {
        guard let doc = PDFDocument(url: url) else { return [] }
        return (0..<doc.pageCount).map { doc.page(at: $0)?.string ?? "" }
    }

    /// Waits for the rebuild a change started: the new working copy, or the error it reported.
    private func rebuilt(_ s: EditSession, _ change: () throws -> Void) async throws -> String? {
        let done = expectation(description: "rebuilt")
        var failure: String?
        s.onWorkingCopyChanged = { _, _ in done.fulfill() }
        s.onPagesChanged = { _ in done.fulfill() }
        s.onError = { failure = $0; done.fulfill() }
        try change()
        await fulfillment(of: [done], timeout: 30)
        s.onWorkingCopyChanged = nil
        s.onPagesChanged = nil
        s.onError = nil
        return failure
    }

    /// The original is moved to the Trash while its tab is open: the edits still rebuild and Save Copy still writes
    /// them, next to where the original was.
    func testSaveAndRebuildStillWorkAfterTheOriginalIsDeleted() async throws {
        let s = try session("Lease")
        defer { s.close() }
        try FileManager.default.removeItem(at: s.original)

        let rebuildError = try await rebuilt(s) { try edit(s, page: 0, "Signed by both") }
        XCTAssertNil(rebuildError, "the rebuild failed once the original was gone")
        XCTAssertTrue(texts(s.workingCopy).first?.contains("Signed by both") == true,
                      "the viewer never got the edit: \(texts(s.workingCopy))")

        var outcome: SaveCopy.Outcome?
        XCTAssertNoThrow(outcome = try SaveCopy.run(s.saveRequest(fallbackFolder: fx.url("Fallback"))),
                         "Save Copy failed once the original was gone")
        let saved = try XCTUnwrap(outcome?.url)
        let pages = texts(saved)
        XCTAssertEqual(pages.count, 3)
        XCTAssertTrue(pages.first?.contains("Signed by both") == true, "the copy lost the edit: \(pages)")
        XCTAssertTrue(pages.last?.contains("Lease page 3") == true, "the copy lost the original's pages: \(pages)")
    }

    /// Another app replaces the original with a different PDF while the tab is open: the copy saved holds what was
    /// on screen (the content at open, with the edits), not the new file's pages.
    func testSaveAppliesEditsToWhatWasOpenedNotToAReplacedOriginal() async throws {
        let s = try session("Contract")
        defer { s.close() }
        let rebuildError = try await rebuilt(s) { try edit(s, page: 1, "Amended clause") }
        XCTAssertNil(rebuildError)

        // Another app writes a different document at the same path.
        let other = fx.textPDF("Other.pdf", pages: 1, label: "Invoice")
        let replacement = try Data(contentsOf: other)
        try replacement.write(to: s.original)
        XCTAssertEqual(texts(s.original).count, 1)

        let saved = try SaveCopy.run(s.saveRequest(fallbackFolder: fx.url("Fallback"))).url
        let pages = texts(saved)
        XCTAssertEqual(pages.count, 3, "the copy was built from the replaced file: \(pages)")
        XCTAssertFalse(pages.joined().contains("Invoice"), "the copy holds the other app's content: \(pages)")
        XCTAssertTrue(pages.dropFirst().first?.contains("Amended clause") == true, "the copy lost the edit: \(pages)")
        XCTAssertTrue(pages.first?.contains("Contract page 1") == true, "the copy lost the original's pages: \(pages)")

        // A rebuild after the swap still shows the opened content too.
        let again = try await rebuilt(s) { try edit(s, page: 2, "Second change") }
        XCTAssertNil(again)
        let shown = texts(s.workingCopy)
        XCTAssertEqual(shown.count, 3, "the rebuild used the replaced file: \(shown)")
        XCTAssertFalse(shown.joined().contains("Invoice"), "the viewer shows the other app's content: \(shown)")
    }
}
