import XCTest
@testable import Stitch

/// L21: some drops on the menu bar icon did nothing and said nothing: a folder with no file Stitch can use,
/// files already in the list, and anything dropped while a job runs.
@MainActor
final class PanelDropTests: XCTestCase {
    var fx: Fixtures!
    var prefs: Preferences!

    override func setUpWithError() throws {
        fx = try Fixtures()
        let defaults = UserDefaults(suiteName: "StitchPanelDropTests")!
        defaults.removePersistentDomain(forName: "StitchPanelDropTests")
        prefs = Preferences(defaults: defaults)
        prefs.saveFolder = fx.url("Saved")
        try FileManager.default.createDirectory(at: prefs.saveFolder, withIntermediateDirectories: true)
        prefs.ocr = false
        prefs.shrink = false
    }
    override func tearDown() { fx.cleanUp() }

    func testAFolderWithNothingUsableSaysSo() throws {
        let folder = fx.url("Notes")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "hello".write(to: folder.appendingPathComponent("readme.txt"), atomically: true, encoding: .utf8)
        let model = AppModel(prefs: prefs)
        model.add([folder])
        XCTAssertTrue(model.files.isEmpty)
        XCTAssertEqual(model.toast, "Nothing in that folder Stitch can use")
    }

    func testDroppingTheSameFileAgainSaysSo() {
        let model = AppModel(prefs: prefs)
        let pdf = fx.textPDF("Lecture 1.pdf", pages: 1, label: "One")
        model.add([pdf])
        model.add([pdf])
        XCTAssertEqual(model.files.count, 1)
        XCTAssertEqual(model.toast, "That file is already in the list")
    }

    func testDroppingDuringAJobSaysItsBusy() async throws {
        let model = AppModel(prefs: prefs)
        model.add([fx.textPDF("Lecture 1.pdf", pages: 1, label: "One"), fx.textPDF("Lecture 2.pdf", pages: 1, label: "Two")])
        model.startMerge()
        let deadline = Date().addingTimeInterval(30)
        while model.screen != .arrange, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        model.merge()
        XCTAssertEqual(model.screen, .working)
        model.add([fx.textPDF("Lecture 3.pdf", pages: 1, label: "Three")])
        XCTAssertEqual(model.toast, AppModel.busyMessage)
        XCTAssertEqual(model.files.count, 2)
        model.cancelJob()
    }
}
