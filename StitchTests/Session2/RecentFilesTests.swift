import XCTest
@testable import Stitch

/// L3: Recent made new bookmarks from plain paths every time the list changed, so a recent file renamed or
/// moved in Finder failed to bookmark and dropped out for good, and refreshing only filtered by path.
@MainActor
final class RecentFilesTests: XCTestCase {
    var fx: Fixtures!
    var prefs: Preferences!

    override func setUpWithError() throws {
        fx = try Fixtures()
        let defaults = UserDefaults(suiteName: "StitchRecentFilesTests")!
        defaults.removePersistentDomain(forName: "StitchRecentFilesTests")
        prefs = Preferences(defaults: defaults)
    }
    override func tearDown() { fx.cleanUp() }

    func testARecentFileRenamedInFinderStaysInTheList() throws {
        let documents = DocumentController(model: AppModel(prefs: prefs))
        let first = fx.textPDF("Lease.pdf", pages: 1, label: "Lease")
        documents.noteRecent(first)
        let renamed = fx.url("Lease (signed).pdf")
        try FileManager.default.moveItem(at: first, to: renamed)
        // Opening something else rewrites the list: the renamed one must survive it.
        documents.noteRecent(fx.textPDF("Other.pdf", pages: 1, label: "Other"))
        documents.refreshRecents()
        XCTAssertEqual(documents.recents.map(\.lastPathComponent), ["Other.pdf", "Lease (signed).pdf"])
        // And after a relaunch.
        let again = DocumentController(model: AppModel(prefs: prefs))
        XCTAssertEqual(again.recents.map(\.lastPathComponent), ["Other.pdf", "Lease (signed).pdf"])
    }

    func testADeletedRecentFileDropsOff() throws {
        let documents = DocumentController(model: AppModel(prefs: prefs))
        let file = fx.textPDF("Gone.pdf", pages: 1, label: "Gone")
        documents.noteRecent(file)
        try FileManager.default.removeItem(at: file)
        documents.refreshRecents()
        XCTAssertTrue(documents.recents.isEmpty)
    }
}
