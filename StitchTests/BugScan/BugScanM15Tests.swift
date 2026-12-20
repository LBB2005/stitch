import XCTest
@testable import Stitch

/// M15: Back from Arrange (to switch on OCR or Shrink, which only Home has) and Merge again rebuilt the grid from
/// scratch: `showArrange()` always called `rebuildArrangement(keepingRemovals: false)`, so removed pages came back and
/// the custom order was lost, silently. Liam's decision: with the same prepared files keep the arrangement as it is;
/// when files were added or removed, keep the removals and order for the files still there, new files at the end.
@MainActor
final class BugScanM15Tests: XCTestCase {
    var fx: Fixtures!
    var prefs: Preferences!

    override func setUpWithError() throws {
        fx = try Fixtures()
        let defaults = UserDefaults(suiteName: "StitchBugScanM15Tests")!
        defaults.removePersistentDomain(forName: "StitchBugScanM15Tests")
        prefs = Preferences(defaults: defaults)
        prefs.saveFolder = fx.url("Saved")
        try FileManager.default.createDirectory(at: prefs.saveFolder, withIntermediateDirectories: true)
        prefs.ocr = false
        prefs.shrink = false
        prefs.stripLocation = false
    }
    override func tearDown() { fx.cleanUp() }

    private func wait(until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(60)
        while !condition(), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func names(_ model: AppModel) -> [String] {
        model.arrangement.pages.map { ref in
            let name = model.files.first { $0.id == ref.fileID }?.baseName ?? "?"
            return "\(name) p\(ref.index + 1)"
        }
    }

    /// Three files on Arrange: Lecture 2's second page removed, Lecture 3 dragged to the front.
    private func arranged() async throws -> (AppModel, [String: UUID]) {
        let urls = [fx.textPDF("Lecture 1.pdf", pages: 1, label: "One"),
                    fx.textPDF("Lecture 2.pdf", pages: 2, label: "Two"),
                    fx.textPDF("Lecture 3.pdf", pages: 1, label: "Three")]
        let model = AppModel(prefs: prefs)
        model.add(urls)
        XCTAssertEqual(model.files.count, 3, "fixture: all three files should be added")
        var ids: [String: UUID] = [:]
        for file in model.files { ids[file.baseName] = file.id }

        model.startMerge()
        try await wait { model.screen == .arrange }
        XCTAssertEqual(model.screen, .arrange, "fixture: never reached Arrange")
        XCTAssertEqual(names(model), ["Lecture 1 p1", "Lecture 2 p1", "Lecture 2 p2", "Lecture 3 p1"],
                       "fixture: the default grid should show every page in order")

        model.removeTile(PageRef(fileID: try XCTUnwrap(ids["Lecture 2"]), index: 1).id)
        model.beginTileDrag(PageRef(fileID: try XCTUnwrap(ids["Lecture 3"]), index: 0).id)
        model.updateDrop(over: PageRef(fileID: try XCTUnwrap(ids["Lecture 1"]), index: 0).id, before: true)
        XCTAssertTrue(model.performDrop(), "fixture: the drag should drop")
        XCTAssertEqual(names(model), ["Lecture 3 p1", "Lecture 1 p1", "Lecture 2 p1"],
                       "fixture: the removal and the drag should show on Arrange")
        return (model, ids)
    }

    /// Back to switch on Shrink, then Merge again with the same files: the grid comes back as it was left.
    func testBackAndMergeAgainKeepsTheArrangement() async throws {
        let (model, _) = try await arranged()
        XCTAssertTrue(model.back())
        XCTAssertEqual(model.screen, .home)
        prefs.shrink = true

        model.startMerge()
        try await wait { model.screen == .arrange }
        XCTAssertEqual(model.screen, .arrange)
        XCTAssertEqual(names(model), ["Lecture 3 p1", "Lecture 1 p1", "Lecture 2 p1"],
                       "Back and Merge again threw away the removed page and the custom order")
    }

    /// A file added on Home goes at the end; the removals and order of the files already there are kept.
    func testAFileAddedOnHomeGoesAtTheEnd() async throws {
        let (model, _) = try await arranged()
        XCTAssertTrue(model.back())
        model.add([fx.textPDF("Lecture 4.pdf", pages: 1, label: "Four")])
        XCTAssertEqual(model.files.count, 4, "fixture: the new file should be added")

        model.startMerge()
        try await wait { model.screen == .arrange }
        XCTAssertEqual(model.screen, .arrange)
        XCTAssertEqual(names(model), ["Lecture 3 p1", "Lecture 1 p1", "Lecture 2 p1", "Lecture 4 p1"],
                       "adding a file threw away the removed page and the custom order")
    }

    /// A file removed on Home leaves the grid; the others keep their removals and order.
    func testAFileRemovedOnHomeKeepsTheRest() async throws {
        let (model, _) = try await arranged()
        XCTAssertTrue(model.back())
        model.remove(try XCTUnwrap(model.files.first { $0.baseName == "Lecture 1" }))

        model.startMerge()
        try await wait { model.screen == .arrange }
        XCTAssertEqual(model.screen, .arrange)
        XCTAssertEqual(names(model), ["Lecture 3 p1", "Lecture 2 p1"],
                       "removing a file threw away the other files' removed page and order")
    }
}
