import XCTest
@testable import Stitch

/// M14: a file left out the first time Merge prepares (it couldn't be read, or needed LibreOffice) is prepared on a
/// retry after Back, but `startMerge` only ever adds to `skipped`, so Arrange, Done and Home keep saying "Left out".
@MainActor
final class BugScanM14Tests: XCTestCase {
    var fx: Fixtures!
    var prefs: Preferences!

    override func setUpWithError() throws {
        fx = try Fixtures()
        let defaults = UserDefaults(suiteName: "StitchBugScanM14Tests")!
        defaults.removePersistentDomain(forName: "StitchBugScanM14Tests")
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

    /// The path the banner suggests, with a file that can't be read standing in for a missing LibreOffice: Merge
    /// leaves it out, Back, the file is fixed, Merge again. It's in the grid now, so nothing may still say it's left out.
    func testAFileConvertedOnARetryIsNoLongerLeftOut() async throws {
        let good = fx.textPDF("Lecture 1.pdf", pages: 1, label: "One")
        let broken = fx.url("Lecture 2.pdf")
        try Data("not a pdf".utf8).write(to: broken)

        let model = AppModel(prefs: prefs)
        model.add([good, broken])
        XCTAssertEqual(model.files.count, 2, "fixture: both files should be added")
        let brokenID = try XCTUnwrap(model.files.first { $0.url.lastPathComponent == "Lecture 2.pdf" }?.id)

        model.startMerge()
        try await wait { model.screen == .arrange }
        XCTAssertEqual(model.screen, .arrange, "fixture: never reached Arrange")
        XCTAssertNotNil(model.skipped[brokenID], "fixture: the unreadable file should be left out the first time")
        XCTAssertNil(model.prepared[brokenID], "fixture: the unreadable file shouldn't be prepared")

        XCTAssertTrue(model.back())
        XCTAssertEqual(model.screen, .home)
        _ = fx.textPDF("Lecture 2.pdf", pages: 2, label: "Two")   // fixed in place, as installing LibreOffice would

        model.startMerge()
        try await wait { model.screen == .arrange && model.prepared[brokenID] != nil }
        XCTAssertEqual(model.screen, .arrange)
        XCTAssertNotNil(model.prepared[brokenID], "fixture: the retry should prepare the fixed file")
        XCTAssertEqual(model.arrangement.pages.filter { $0.fileID == brokenID }.count, 2,
                       "fixture: the fixed file's pages should be in the grid")

        XCTAssertNil(model.skipped[brokenID],
                     "the file is in the grid but still marked left out: \(model.skipped[brokenID] ?? "")")
        let shownOnArrange = model.orderedFiles.compactMap { model.skipped[$0.id] }   // what ArrangeView lists
        XCTAssertEqual(shownOnArrange, [], "Arrange still says Left out: \(shownOnArrange)")

        model.merge()
        try await wait { model.screen == .done }
        let result = try XCTUnwrap(model.result, "merge didn't finish")
        XCTAssertEqual(result.skipped, [], "Done says Left out: \(result.skipped) though the file was merged")
        XCTAssertEqual(result.pageCount, 3)
    }
}
