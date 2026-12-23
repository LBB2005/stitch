import PDFKit
import XCTest
@testable import Stitch

/// Ask AI on a password-protected PDF: its working copies keep the password, so the pages are read with it;
/// without it nothing is read (and nothing sent).
final class AIPasswordTests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func locked(_ name: String, from url: URL) throws -> URL {
        let doc = try XCTUnwrap(PDFDocument(url: url))
        let out = fx.url(name)
        XCTAssertTrue(doc.write(to: out, withOptions: [.userPasswordOption: "open sesame", .ownerPasswordOption: "owner"]))
        XCTAssertTrue(PDFDocument(url: out)?.isLocked == true)
        return out
    }

    func testTheTextIsReadWithThePassword() async throws {
        let url = try locked("Locked.pdf", from: fx.textPDF("Plain.pdf", pages: 2, label: "Rent"))
        let pages = await AIPages.read(url: url, password: "open sesame")
        XCTAssertEqual(pages.count, 2)
        XCTAssertTrue(pages[0].text.contains("Rent"), pages[0].text)
    }

    func testWithoutThePasswordNothingIsRead() async throws {
        let url = try locked("Locked.pdf", from: fx.textPDF("Plain.pdf", pages: 2, label: "Rent"))
        let pages = await AIPages.read(url: url, password: nil)
        let prepared = AIAnalysis.prepare(.summarize, title: "Locked", pages: pages)
        XCTAssertTrue(prepared.sentPages.isEmpty, "\(prepared.sentPages)")
        XCTAssertFalse(prepared.prompt.contains("Rent"))
    }

    func testALockedScanIsReadWithOCR() async throws {
        let url = try locked("LockedScan.pdf", from: fx.scannedPDF("Scan.pdf", words: "Deposit is due at signing"))
        let pages = await AIPages.read(url: url, password: "open sesame")
        XCTAssertEqual(pages.first?.fromScan, true)
        XCTAssertTrue(pages.first?.text.contains("Deposit") == true, pages.first?.text ?? "")
    }
}
