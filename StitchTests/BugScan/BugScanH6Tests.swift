import PDFKit
import UniformTypeIdentifiers
import XCTest
@testable import Stitch

/// H6: Cancel in the menu bar panel. The pipeline never checked for cancellation before moving the finished file
/// into the save folder, and kept the JPEGs (and the new folder) already written. And a cancelled job, when it
/// finally unwound, called `go(returnScreen)` even if a newer job was running by then, flipping the panel off
/// its Working screen.
@MainActor
final class BugScanH6Tests: XCTestCase {
    var fx: Fixtures!
    var out: URL!

    override func setUpWithError() throws {
        fx = try Fixtures()
        out = fx.url("Saved")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    }
    override func tearDown() { fx.cleanUp() }

    private func saved() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: out.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    private func options(_ base: String) -> JobOptions {
        JobOptions(ocr: false, shrink: false, targetBytes: 30_000_000, stripLocation: false, folder: out, baseName: base)
    }

    /// Cancels the running task from inside the pipeline's progress callback (it runs on the job's own task).
    nonisolated private static func cancelCurrentTask() {
        withUnsafeCurrentTask { $0?.cancel() }
    }

    /// Cancel pressed while the last page is being read (OCR): the rest of the merge (writing the file, adding
    /// bookmarks, moving it into the save folder) never checked, so nothing may land in the save folder.
    func testCancelledMergeSavesNothing() async throws {
        let pdf = fx.scannedPDF("Scan.pdf", words: "Scanned words to read")
        let id = UUID()
        let sources = [id: PreparedFile(fileID: id, pdfURL: pdf, pageCount: 1, title: "Scan")]
        let pages = [PageRef(fileID: id, index: 0)]
        let work = try Workspace.makeJobDir()
        defer { Workspace.remove(work) }
        var opts = options("Merged")
        opts.ocr = true

        let outcome = await Task.detached {
            Result {
                try Pipeline.merge(pages: pages, sources: sources, options: opts, workDir: work, skipped: []) { update in
                    if update.message.hasPrefix("Reading text") { Self.cancelCurrentTask() }
                }
            }
        }.value

        if case .success = outcome { XCTFail("a cancelled merge finished as if it hadn't been cancelled") }
        XCTAssertEqual(saved(), [], "the cancelled merge still landed in the save folder")
    }

    /// Cancel pressed while the second of three images converts: the JPEGs already written and their new folder go.
    func testCancelledJPEGConversionLeavesNothingBehind() async throws {
        let files = try (1...3).map { n in
            try XCTUnwrap(InputFile.load(fx.image("Photo \(n).png", type: .png)))
        }
        let opts = options("Photos")

        let outcome = await Task.detached {
            Result {
                try Pipeline.convertToJPEG(files, options: opts) { update in
                    if update.message.contains("Photo 2") { Self.cancelCurrentTask() }
                }
            }
        }.value

        if case .success = outcome { XCTFail("a cancelled conversion finished as if it hadn't been cancelled") }
        XCTAssertEqual(saved(), [], "the cancelled conversion left files in the save folder")
    }

    /// Convert, Cancel, Convert again straight away: the first job unwinding must not pull the panel off the
    /// second job's Working screen, and only the second job's files are saved.
    func testLateCancelDoesNotDerailTheNextJob() async throws {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchBugScanH6Tests")!)
        prefs.saveFolder = out
        prefs.ocr = false
        prefs.shrink = false
        prefs.stripLocation = false
        let model = AppModel(prefs: prefs)
        let count = 24
        let images = (1...count).map { fx.image("Scan \($0).png", type: .png, width: 2400, height: 1800) }
        model.add(images)
        XCTAssertEqual(model.screen, .home)
        XCTAssertTrue(model.canConvertToJPEG)

        model.convertToJPEG()
        XCTAssertEqual(model.screen, .working)
        model.cancelJob()
        XCTAssertEqual(model.screen, .home)
        model.convertToJPEG()
        XCTAssertEqual(model.screen, .working)

        var screens: [AppModel.Screen] = []
        let deadline = Date().addingTimeInterval(120)
        while model.screen == .working, Date() < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        screens.append(model.screen)
        // If the panel left Working early, let the second job finish so the folder check below is fair.
        while model.result == nil, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertEqual(screens.first, .done,
                       "the first job's late unwind moved the panel off the second job's Working screen")
        XCTAssertEqual(model.result?.outputs.count, count)
        let folders = saved()
        XCTAssertEqual(folders.count, 1, "only the second job's folder should be saved: \(folders)")
        if let folder = model.result?.outputs.first?.deletingLastPathComponent() {
            XCTAssertEqual(folders, [folder.lastPathComponent])
        }
    }
}
