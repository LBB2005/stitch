import PDFKit
import UniformTypeIdentifiers
import XCTest
@testable import Stitch

/// M1: MergeJob (the start window's and the Combine panel's merge). Its completion never checked whether the run
/// was cancelled or replaced: a success that arrived after Cancel still set Done and opened the file, and a
/// cancelled run's late unwind (`phase = .ready`) landed in the middle of the next run.
@MainActor
final class BugScanM1Tests: XCTestCase {
    var fx: Fixtures!
    var out: URL!
    var prefs: Preferences!

    override func setUpWithError() throws {
        fx = try Fixtures()
        out = fx.url("Saved")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        prefs = Preferences(defaults: UserDefaults(suiteName: "StitchBugScanM1Tests")!)
        prefs.saveFolder = out
        prefs.ocr = false
        prefs.shrink = false
        prefs.stripLocation = false
    }
    override func tearDown() { fx.cleanUp() }

    private func saved() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: out.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    /// Blocks the main thread (synchronously) until the background work has moved its file into the save folder.
    private func holdMainActorUntilSaved() {
        let deadline = Date().addingTimeInterval(60)
        while saved().isEmpty, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.005)
        }
    }

    /// Cancel pressed after the merge already wrote its file but before the job got back to the main actor
    /// (the main thread is busy, as it is when the person clicks): the job must not finish as Done, must not
    /// open the file, and must take back what it saved.
    func testSuccessArrivingAfterCancelIsDropped() async throws {
        let job = MergeJob(prefs: prefs)
        job.add([fx.heavyPDF("Big.pdf", pages: 12), fx.textPDF("Notes.pdf", pages: 2, label: "Notes")])
        XCTAssertTrue(job.canRun)
        var opened: [JobResult] = []
        job.onFinished = { opened.append($0) }

        job.run()
        XCTAssertEqual(job.phase, .working)
        // Let the job's task start its background work (its first progress update reaches the main actor)...
        let started = Date().addingTimeInterval(30)
        while job.progress.message == "Preparing…", Date() < started {
            try await Task.sleep(for: .milliseconds(1))
        }
        XCTAssertTrue(saved().isEmpty, "fixture: the merge finished before the test could hold the main actor")
        // ...then hold the main actor until the background work has saved the file, then click Cancel.
        holdMainActorUntilSaved()
        XCTAssertFalse(saved().isEmpty, "fixture: the merge never saved its file")
        job.cancel()
        XCTAssertEqual(job.phase, .ready)

        // Let the job's task unwind.
        let settle = Date().addingTimeInterval(3)
        while opened.isEmpty, job.phase == .ready, Date() < settle {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertTrue(opened.isEmpty, "a cancelled merge still opened its result")
        XCTAssertEqual(job.phase, .ready, "a cancelled merge still finished as Done")
        XCTAssertNil(job.result, "a cancelled merge still kept its result")
        XCTAssertEqual(saved(), [], "a cancelled merge still left its file in the save folder")
    }

    /// Convert, Cancel, Convert again straight away: the first run unwinding must not flip the second run out of
    /// Working, and only the second run's result opens.
    func testLateCancelDoesNotDerailTheNextRun() async throws {
        let job = MergeJob(prefs: prefs)
        let count = 24
        job.add((1...count).map { fx.image("Scan \($0).png", type: .png, width: 2400, height: 1800) })
        XCTAssertEqual(job.output, .jpeg)
        var opened: [JobResult] = []
        job.onFinished = { opened.append($0) }

        job.run()
        XCTAssertEqual(job.phase, .working)
        job.cancel()
        XCTAssertEqual(job.phase, .ready)
        job.run()
        XCTAssertEqual(job.phase, .working)

        let deadline = Date().addingTimeInterval(120)
        while job.phase == .working, Date() < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        let firstPhaseAfterWorking = job.phase
        // If the run left Working early, let the second run finish so the checks below are fair.
        while opened.isEmpty, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertEqual(firstPhaseAfterWorking, .done,
                       "the first run's late unwind moved the job off the second run's Working phase")
        XCTAssertEqual(opened.count, 1, "only the second run should open its result")
        XCTAssertEqual(opened.first?.outputs.count, count)
        XCTAssertEqual(saved().count, 1, "only the second run's folder should be saved: \(saved())")
    }
}
