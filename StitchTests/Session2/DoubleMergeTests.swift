import XCTest
@testable import Stitch

/// L19: Merge (on Arrange) and Split (on Done) start a job without checking the screen. A double click
/// started it twice, the second time with Working as the screen to go back to, so Cancel stayed on Working.
@MainActor
final class DoubleMergeTests: XCTestCase {
    var fx: Fixtures!
    var prefs: Preferences!

    override func setUpWithError() throws {
        fx = try Fixtures()
        let defaults = UserDefaults(suiteName: "StitchDoubleMergeTests")!
        defaults.removePersistentDomain(forName: "StitchDoubleMergeTests")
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
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition())
    }

    func testDoubleClickingMergeThenCancelGoesBackToArrange() async throws {
        let model = AppModel(prefs: prefs)
        model.add([fx.textPDF("Lecture 1.pdf", pages: 1, label: "One"), fx.textPDF("Lecture 2.pdf", pages: 1, label: "Two")])
        model.startMerge()
        try await wait { model.screen == .arrange }
        model.merge()
        model.merge()
        XCTAssertEqual(model.screen, .working)
        model.cancelJob()
        XCTAssertEqual(model.screen, .arrange, "Cancel goes back to where Merge was clicked")
    }
}
