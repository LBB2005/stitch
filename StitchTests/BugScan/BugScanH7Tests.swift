import XCTest
@testable import Stitch

/// H7: `SaveCopy.sameFile` compared a symlink's own identity, so a PDF opened through a symlink could have
/// its original replaced by Save Copy As… onto the real file.
@MainActor
final class BugScanH7Tests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func assertRefusesToReplaceOriginal(_ request: SaveCopy.Request, _ message: String,
                                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try SaveCopy.run(request), message, file: file, line: line) { error in
            XCTAssertEqual((error as? SaveCopy.Failure)?.errorDescription,
                           SaveCopy.Failure.wouldReplaceOriginal.errorDescription, file: file, line: line)
        }
    }

    /// The tab's session is opened on the link (DocumentController keeps the URL as given); Save Copy As…
    /// picks the real file, as if the person confirmed Replace in the save panel.
    func testSaveCopyAsOntoTheRealFileOfASymlinkedOriginalIsRefused() throws {
        let real = fx.textPDF("Lease.pdf", pages: 2, label: "Lease")
        let link = fx.url("link.pdf")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let before = try fx.digest(real)

        let session = try EditSession(original: link, password: nil)
        assertRefusesToReplaceOriginal(session.saveRequest(fallbackFolder: fx.dir, exactDestination: real),
                                       "Save Copy As onto the file the link points to must be refused")

        // Opened through a symlinked folder instead of a symlinked file.
        let folderLink = fx.url("Linked Folder")
        try FileManager.default.createSymbolicLink(at: folderLink, withDestinationURL: fx.dir)
        let viaFolder = try EditSession(original: folderLink.appendingPathComponent("Lease.pdf"), password: nil)
        assertRefusesToReplaceOriginal(viaFolder.saveRequest(fallbackFolder: fx.dir, exactDestination: real),
                                       "an original reached through a symlinked folder is still the original")

        // Another tab has the original open through the link: it's protected too.
        let other = try EditSession(original: fx.textPDF("Other.pdf", pages: 1, label: "Other"), password: nil)
        assertRefusesToReplaceOriginal(other.saveRequest(fallbackFolder: fx.dir, exactDestination: real, protected: [link]),
                                       "another tab's original, opened through a link, must not be replaced")

        XCTAssertEqual(try fx.digest(real), before, "the original was overwritten")
        XCTAssertTrue(SaveCopy.sameFile(link, real))
        XCTAssertTrue(SaveCopy.sameFile(real, link))
    }
}
