import PDFKit
import XCTest
@testable import Stitch

/// H4: every rebuild and every save drew each text edit to `workDir/text-<edit id>.pdf`, placed it, then deleted
/// it. A rebuild and a save (⌘S with the inline editor open), or two rebuilds, ran at once on the same names, so one
/// deleted or rewrote a stamp while the other was placing it. And `rebuild?.cancel()` only cancelled the outer task:
/// the detached work kept running and left its `working-<gen>.pdf` in the work folder.
@MainActor
final class BugScanH4Tests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func session(_ label: String) throws -> EditSession {
        let session = try EditSession(original: fx.textPDF("\(label).pdf", pages: 3, label: label), password: nil)
        session.undoManager.groupsByEvent = false
        return session
    }

    private func step(_ session: EditSession, _ body: () -> Void) {
        session.undoManager.beginUndoGrouping()
        body()
        session.undoManager.endUndoGrouping()
    }

    private func edit(_ s: EditSession, page: Int, _ text: String) throws {
        let block = try XCTUnwrap(s.blocks(onPage: page).first, "page \(page) has text to edit")
        step(s) { s.commitText(text, for: block, editing: nil) }
    }

    private func pageText(_ url: URL, _ page: Int) -> String {
        PDFDocument(url: url)?.page(at: page)?.string ?? ""
    }

    /// Several saves of the same edits run at once in the session's one work folder, as a save and a rebuild do
    /// when ⌘S commits the inline editor. Each must stamp every edit.
    func testRendersRunningAtOnceDontShareStampFiles() async throws {
        let s = try session("Race")
        defer { s.close() }
        let done = expectation(description: "rebuilt")
        s.onWorkingCopyChanged = { _, _ in done.fulfill() }
        for page in 0..<3 { try edit(s, page: page, "Fresh text \(page + 1)") }
        await fulfillment(of: [done], timeout: 30)
        s.onWorkingCopyChanged = nil

        let request = s.saveRequest(fallbackFolder: fx.dir)
        var failures: [String] = []
        for _ in 0..<4 {
            let results = await withTaskGroup(of: Result<URL, Error>.self) { group in
                for _ in 0..<12 {
                    group.addTask { Result { try SaveCopy.render(request) } }
                }
                var all: [Result<URL, Error>] = []
                for await r in group { all.append(r) }
                return all
            }
            for result in results {
                switch result {
                case .failure(let error):
                    failures.append("render failed: \(error.localizedDescription)")
                case .success(let url):
                    for page in 0..<3 where !pageText(url, page).contains("Fresh text \(page + 1)") {
                        failures.append("page \(page + 1) lost its edit: \(pageText(url, page))")
                    }
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
        XCTAssertEqual(failures.count, 0, "renders running at once broke each other: \(Set(failures).sorted())")
    }

    /// Three quick edits start three rebuilds; the first two are superseded. They must stop and leave nothing
    /// behind: the work folder ends with only the opening copy and the one the viewer shows.
    func testSupersededRebuildsStopAndLeaveNoWorkingCopies() async throws {
        let s = try session("Quick")
        defer { s.close() }
        let done = expectation(description: "rebuilt")
        s.onWorkingCopyChanged = { _, _ in done.fulfill() }
        for page in 0..<3 { try edit(s, page: page, "Quick edit \(page + 1)") }
        await fulfillment(of: [done], timeout: 30)
        s.onWorkingCopyChanged = nil
        XCTAssertTrue(pageText(s.workingCopy, 0).contains("Quick edit 1"))
        XCTAssertTrue(pageText(s.workingCopy, 2).contains("Quick edit 3"))

        let expected: Set<String> = ["working-0.pdf", s.workingCopy.lastPathComponent]
        func leftovers() -> Set<String> {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: s.workDir.path)) ?? []
            return Set(names.filter { $0.hasPrefix("working-") })
        }
        // The superseded rebuilds may still be winding down; give them a moment to stop and clean up.
        let deadline = Date().addingTimeInterval(10)
        while leftovers() != expected, Date() < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(leftovers(), expected, "superseded rebuilds left their working copies behind")
    }
}
