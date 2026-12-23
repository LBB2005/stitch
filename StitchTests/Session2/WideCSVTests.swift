import PDFKit
import XCTest
@testable import Stitch

/// L14: past about 150 columns a column's usable width went negative and every cell drew only its first
/// character; between about 45 and 120 columns numbers wrapped a digit or two per line. Wide tables are now
/// split into bands of columns across pages, each with its own header.
final class WideCSVTests: XCTestCase {
    var fx: Fixtures!
    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func value(_ r: Int, _ c: Int) -> String { "\(10_000 + r * 1_000 + c).25" }

    /// Writes a CSV of `columns` × `rows` numbers, converts it, and returns the PDF's words and page count.
    private func convert(columns: Int, rows: Int) throws -> (words: Set<String>, pages: Int, text: String) {
        let header = (0..<columns).map { "C\($0 + 1)" }.joined(separator: ",")
        let body = (0..<rows).map { r in (0..<columns).map { value(r, $0) }.joined(separator: ",") }
        let csv = fx.url("Wide.csv")
        try ([header] + body).joined(separator: "\n").write(to: csv, atomically: true, encoding: .utf8)
        let pdf = fx.url("Wide.pdf")
        try CSVConverter.writePDF(from: csv, to: pdf)
        let doc = try XCTUnwrap(PDFDocument(url: pdf))
        let text = (0..<doc.pageCount).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n")
        return (Set(text.split(whereSeparator: { $0.isWhitespace })).reduce(into: Set<String>()) { $0.insert(String($1)) },
                doc.pageCount, text)
    }

    func testAVeryWideTableKeepsEveryCellWhole() throws {
        let out = try convert(columns: 160, rows: 3)
        let missing = (0..<3).flatMap { r in (0..<160).map { value(r, $0) } }.filter { !out.words.contains($0) }
        XCTAssertEqual(missing.count, 0, "cells cut short, e.g. \(missing.prefix(3))")
        XCTAssertGreaterThan(out.pages, 1, "the columns are spread over several pages")
        XCTAssertTrue(out.text.contains("C160"), "every column keeps its header")
    }

    func testAModeratelyWideTableDoesntWrapItsNumbers() throws {
        let out = try convert(columns: 60, rows: 3)
        let missing = (0..<3).flatMap { r in (0..<60).map { value(r, $0) } }.filter { !out.words.contains($0) }
        XCTAssertEqual(missing.count, 0, "numbers broken across lines, e.g. \(missing.prefix(3))")
    }

    func testANarrowTableIsUnchanged() throws {
        let out = try convert(columns: 6, rows: 3)
        XCTAssertEqual(out.pages, 1)
        XCTAssertFalse(out.text.contains("columns"), "no band label when everything fits")
    }
}
