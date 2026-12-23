import PDFKit
import XCTest
@testable import Stitch

/// Opening a PDF over 200 pages skips the background text read, but still marked the text as read: once enough
/// pages were deleted to get under 200, To-Do read every remaining page's text on the main thread at once.
@MainActor
final class LongDocumentTextTests: XCTestCase {
    func testALongDocumentsTextIsNotTreatedAsAlreadyRead() async throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let url = fx.url("Long.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        for n in 1...205 {
            ctx.beginPDFPage(nil)
            fx.draw("Page \(n) of the long document", in: ctx, at: CGPoint(x: 72, y: 700), size: 12)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        let session = try EditSession(original: url, password: nil)
        defer { session.close() }
        let read = expectation(description: "background read finished")
        session.readTextInBackground(maxPages: 200) { read.fulfill() }
        await fulfillment(of: [read], timeout: 20)
        XCTAssertNil(session.readableBlocksIfRead(onPage: 100), "page 101 wasn't read, so it isn't ready to use")
        XCTAssertNotNil(session.readableBlocks(onPage: 100), "asked for directly, it is still read")
        XCTAssertNotNil(session.readableBlocksIfRead(onPage: 100), "and from then on it's cached")
    }
}
