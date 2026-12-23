import XCTest
@testable import Stitch

/// Opening a damaged file showed MuPDF's own words ("no objects found", "invalid key in dict") under
/// "Couldn't open …", and a PDF with no pages opened into an empty window.
@MainActor
final class OpenDamagedTests: XCTestCase {
    var fx: Fixtures!
    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func message(opening url: URL) -> String? {
        do {
            let session = try EditSession(original: url, password: nil)
            session.close()
            return nil
        } catch { return error.localizedDescription }
    }

    func testADamagedFileSaysSoInPlainWords() throws {
        let junk = fx.url("Junk.pdf")
        try Data("this is not a pdf".utf8).write(to: junk)
        let empty = fx.url("Empty.pdf")
        FileManager.default.createFile(atPath: empty.path, contents: Data())
        let cut = fx.url("Cut.pdf")
        try Data(try Data(contentsOf: fx.textPDF("Good.pdf", pages: 3, label: "Good")).prefix(400)).write(to: cut)
        for url in [junk, empty, cut] {
            XCTAssertEqual(message(opening: url), "It may be damaged, or it isn't a PDF.", url.lastPathComponent)
        }
    }

    func testAPDFWithNoPagesIsRefused() throws {
        let zero = fx.url("Zero.pdf")
        try Data("""
        %PDF-1.4
        1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj
        2 0 obj << /Type /Pages /Kids [] /Count 0 >> endobj
        trailer << /Root 1 0 R >>
        %%EOF
        """.utf8).write(to: zero)
        XCTAssertEqual(message(opening: zero), "It has no pages.")
    }

    func testAGoodPDFStillOpens() throws {
        XCTAssertNil(message(opening: fx.textPDF("Good.pdf", pages: 2, label: "Good")))
    }
}
