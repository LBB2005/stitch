import XCTest
@testable import Stitch

/// L23: every menu bar run (merged, OCR'd, shrunk and bookmarked copies, cancelled and failed runs too) shared
/// one work folder that only Start Over or Quit cleared, so a menu bar app left running for weeks piled up
/// copies of everything it merged. Each run now has its own folder, removed when the run is over.
@MainActor
final class RunFolderTests: XCTestCase {
    var fx: Fixtures!
    var prefs: Preferences!

    override func setUpWithError() throws {
        fx = try Fixtures()
        let defaults = UserDefaults(suiteName: "StitchRunFolderTests")!
        defaults.removePersistentDomain(forName: "StitchRunFolderTests")
        prefs = Preferences(defaults: defaults)
        prefs.saveFolder = fx.url("Saved")
        try FileManager.default.createDirectory(at: prefs.saveFolder, withIntermediateDirectories: true)
        prefs.ocr = true
        prefs.shrink = false
        prefs.stripLocation = false
    }
    override func tearDown() { fx.cleanUp() }

    private func wait(until condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(60)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition())
    }

    private func pdfs(under dir: URL) -> [String] {
        let all = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        return all.filter { $0.pathExtension == "pdf" }.map(\.lastPathComponent)
    }

    func testMergingAgainAndAgainLeavesOnlyThePreparedFiles() async throws {
        let model = AppModel(prefs: prefs)
        defer { model.startOver() }
        model.add([fx.textPDF("Lecture 1.pdf", pages: 1, label: "One"), fx.textPDF("Lecture 2.pdf", pages: 1, label: "Two")])
        model.startMerge()
        try await wait { model.screen == .arrange }
        let work = try XCTUnwrap(model.workFolder)
        let prepared = Set(pdfs(under: work))
        for _ in 0..<3 {
            model.merge()
            try await wait { model.screen == .done }
            model.go(.arrange, forward: false)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: prefs.saveFolder.path).count, 3, "three merges")
        XCTAssertEqual(Set(pdfs(under: work)), prepared, "no merged, OCR'd or bookmarked copies left behind")
    }

    /// An over-limit result keeps its run folder: Split reads the best copy from it. Split then lets it go.
    func testAnOverLimitResultCanStillBeSplit() async throws {
        prefs.ocr = false
        prefs.shrink = true
        prefs.targetMB = 1
        let model = AppModel(prefs: prefs)
        defer { model.startOver() }
        model.add([fx.heavyPDF("Scan 1.pdf", pages: 3), fx.heavyPDF("Scan 2.pdf", pages: 3)])
        model.startMerge()
        try await wait { model.screen == .arrange }
        model.merge()
        try await wait { model.screen == .done }
        let over = try XCTUnwrap(model.result?.overLimit, "six noisy photos can't fit in 1 MB")
        XCTAssertTrue(FileManager.default.fileExists(atPath: over.best.path), "the best copy is still there to split")
        model.splitIntoParts()
        try await wait { model.screen == .done && model.result?.title.hasPrefix("Split") == true }
        XCTAssertGreaterThanOrEqual(model.result?.outputs.count ?? 0, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: over.best.path), "and once split, it goes")
    }
}
