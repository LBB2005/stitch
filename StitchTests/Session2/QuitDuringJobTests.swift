import XCTest
@testable import Stitch

/// L23 (part 2): Quit from the menu bar icon's menu (or ⌘Q) during a merge quit at once: only unsaved document
/// tabs were asked about. Running jobs (the menu bar's, a start canvas's, a Combine panel's) now ask first.
@MainActor
final class QuitDuringJobTests: XCTestCase {
    func testTheQuestionNamesWhatStops() {
        XCTAssertEqual(AppDelegate.quitQuestion(running: 1).title, "Stop the job that's still running and quit?")
        XCTAssertEqual(AppDelegate.quitQuestion(running: 2).title, "Stop the 2 jobs that are still running and quit?")
        XCTAssertTrue(AppDelegate.quitQuestion(running: 1).message.contains("Your files are left as they are"))
    }

    func testARunningStartCanvasMergeCounts() async throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchQuitDuringJobTests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        XCTAssertEqual(documents.runningJobs, 0)
        documents.showHome()
        let start = try XCTUnwrap(documents.starts.last)
        defer { start.close() }
        start.job.add([fx.heavyPDF("Scan 1.pdf", pages: 2), fx.heavyPDF("Scan 2.pdf", pages: 2)])
        start.job.run()
        XCTAssertTrue(start.job.isWorking)
        XCTAssertEqual(documents.runningJobs, 1)
        start.job.cancel()
    }
}
