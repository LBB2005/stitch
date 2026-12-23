import PDFKit
import XCTest
@testable import Stitch

/// Ask AI on a scan: pages with no text layer are read with OCR on this Mac (in memory; the file isn't
/// changed), so there's something to ask about, and "What was sent" says which pages were scans.
final class AIScanReadingTests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    func testAScannedPageIsReadWithOCR() async throws {
        let scan = fx.scannedPDF("Scan.pdf", words: "Rent is due on the first")
        let before = try Data(contentsOf: scan)
        let pages = await AIPages.read(url: scan, password: nil)
        XCTAssertEqual(pages.count, 1)
        XCTAssertTrue(pages[0].fromScan)
        XCTAssertTrue(pages[0].text.contains("Rent"), pages[0].text)
        XCTAssertEqual(try Data(contentsOf: scan), before, "the file isn't changed")
    }

    func testOnlyPagesWithoutTextAreRead() async throws {
        let mixed = fx.linkedPDF("Mixed.pdf", pages: 3, scans: [1])
        let pages = await AIPages.read(url: mixed, password: nil)
        XCTAssertEqual(pages.map(\.fromScan), [false, true, false])
        XCTAssertTrue(pages[0].text.contains("Linked page 1"))
        XCTAssertTrue(pages[1].text.contains("Scanned"), pages[1].text)
    }

    func testAtMostTheLimitIsRead() async throws {
        let scans = fx.linkedPDF("Scans.pdf", pages: 3, scans: [0, 1, 2])
        let seen = Seen()
        let pages = await AIPages.read(url: scans, password: nil, limit: 2) { done, total in
            seen.add(done * 10 + total)
        }
        XCTAssertEqual(pages.map(\.fromScan), [true, true, false])
        XCTAssertEqual(pages[2].text.trimmingCharacters(in: .whitespacesAndNewlines).count < 4, true)
        XCTAssertEqual(seen.values, [2, 12], "progress: page 1 of 2, then 2 of 2")
    }

    func testScannedPagesAreNamedInThePromptAndInWhatWasSent() {
        let pages = [AIAnalysis.Page(number: 1, text: "Lease"), AIAnalysis.Page(number: 2, text: "Rent is due", fromScan: true)]
        let prepared = AIAnalysis.prepare(.summarize, title: "Lease", pages: pages)
        XCTAssertEqual(prepared.scannedPages, [2])
        XCTAssertTrue(prepared.prompt.contains("read with OCR"), prepared.prompt)
        let said = AIAnswerText.describe(prepared)
        XCTAssertTrue(said.contains("Page 2 was a scan"), said)
    }
}

private final class Seen: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Int] = []
    func add(_ value: Int) { lock.withLock { all.append(value) } }
    var values: [Int] { lock.withLock { all } }
}
