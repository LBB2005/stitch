import XCTest
@testable import Stitch

/// L7: `smu_page_chars` (and `smu_page_objects`, the same pattern) kept their result list in a local struct
/// changed inside `fz_try`, whose value isn't defined after MuPDF's longjmp lands in `fz_catch`. The lists now
/// live on the heap behind a volatile pointer. These pin the error path: a failed read throws, and the
/// document still reads afterwards.
final class ShimCatchTests: XCTestCase {
    func testAFailedReadThrowsAndTheDocumentStillWorks() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let doc = try MuPDFDocument(url: fx.textPDF("Doc.pdf", pages: 2, label: "Doc"))
        for _ in 0..<50 {
            XCTAssertThrowsError(try doc.chars(onPage: 7))
            XCTAssertThrowsError(try doc.objects(onPage: 7))
        }
        let text = String(String.UnicodeScalarView(try doc.chars(onPage: 1).map(\.scalar)))
        XCTAssertTrue(text.contains("Doc page 2"), text)
        let photo = try MuPDFDocument(url: fx.heavyPDF("Photo.pdf", pages: 1, imagePixels: 300))
        XCTAssertThrowsError(try photo.objects(onPage: 3))
        XCTAssertFalse(try photo.objects(onPage: 0).isEmpty, "the page's picture is found")
    }
}
