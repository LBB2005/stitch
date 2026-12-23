import XCTest
@testable import Stitch

/// L25: after a rebuild that swapped in only the changed pages, the previous working copy was deleted even
/// though pages still on screen came from it (safe only while PDFKit happened to keep the file open).
final class ShownCopiesTests: XCTestCase {
    private let base = URL(fileURLWithPath: "/w/working-0.pdf")
    private func copy(_ n: Int) -> URL { URL(fileURLWithPath: "/w/working-\(n).pdf") }

    func testACopyStaysWhileAPageComesFromIt() {
        var shown = ShownCopies(base: base)
        XCTAssertEqual(shown.show(copy(1), pages: [0]), [], "page 0 now comes from copy 1; the rest from the base")
        XCTAssertEqual(shown.show(copy(2), pages: [2]), [], "page 0 still comes from copy 1")
        XCTAssertEqual(shown.inUse, [base, copy(1), copy(2)])
    }

    func testACopyGoesOnceNoPageComesFromIt() {
        var shown = ShownCopies(base: base)
        _ = shown.show(copy(1), pages: [0])
        XCTAssertEqual(shown.show(copy(2), pages: [0]), [copy(1)])
    }

    func testAWholeSwapLetsEveryEarlierCopyGo() {
        var shown = ShownCopies(base: base)
        _ = shown.show(copy(1), pages: [0])
        _ = shown.show(copy(2), pages: [3])
        XCTAssertEqual(Set(shown.showWhole(copy(3))), [base, copy(1), copy(2)])
        XCTAssertEqual(shown.inUse, [copy(3)])
    }

    /// In a real session: two edits on different pages, and the first edit's copy is still on disk.
    @MainActor
    func testEditingAnotherPageKeepsTheCopyThePreviousEditCameFrom() async throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let session = try EditSession(original: fx.textPDF("Doc.pdf", pages: 3, label: "Doc"), password: nil)
        defer { session.close() }
        var swaps: [URL] = []
        session.onWorkingCopyChanged = { url, _ in swaps.append(url) }
        session.onPagesChanged = { url in swaps.append(url) }
        func waitForSwap(_ count: Int) async throws {
            let deadline = Date().addingTimeInterval(20)
            while swaps.count < count, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
            XCTAssertEqual(swaps.count, count)
        }
        let first = try XCTUnwrap(session.blocks(onPage: 0).first)
        session.commitText("Edited on page one", for: first, editing: nil)
        try await waitForSwap(1)
        let third = try XCTUnwrap(session.blocks(onPage: 2).first)
        session.commitText("Edited on page three", for: third, editing: nil)
        try await waitForSwap(2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: swaps[0].path), "page one is still drawn from it")
    }
}
