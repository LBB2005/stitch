import PDFKit
import XCTest
@testable import Stitch

/// A cell taller than a page was cut at the page's height: a 600-word notes cell kept words 1–332, and the rest
/// were in neither the page nor its text.
final class CSVTallCellTests: XCTestCase {
    func testEveryWordOfATallCellIsInThePDF() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let words = (1...600).map { "word\($0)" }.joined(separator: " ")
        let src = dir.appendingPathComponent("notes.csv"), dst = dir.appendingPathComponent("notes.pdf")
        try "ID,Notes\n1,\"\(words)\"\n2,short\n".write(to: src, atomically: true, encoding: .utf8)
        try CSVConverter.writePDF(from: src, to: dst)
        let doc = try XCTUnwrap(PDFDocument(url: dst))
        let text = (0..<doc.pageCount).compactMap { doc.page(at: $0)?.string }.joined(separator: " ")
        let found = Set(text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).map(String.init))
        let missing = (1...600).filter { !found.contains("word\($0)") }
        XCTAssertEqual(missing, [], "\(missing.count) words left out")
        XCTAssertTrue(found.contains("short"), "the next row is still there")
        XCTAssertGreaterThanOrEqual(doc.pageCount, 2)
        XCTAssertEqual(text.components(separatedBy: "word600").count - 1, 1, "each piece drawn once")
        XCTAssertEqual(text.components(separatedBy: "short").count - 1, 1)
    }

    func testRepaginatingDoesntRepeatPages() {
        let table = CSVConverter.Table(rows: [["A", "B"]] + (1...200).map { ["\($0)", "value \($0)"] })
        let layout = CSVConverter.layout(table)
        XCTAssertEqual(CSVConverter.paginate(table, layout).pages, layout.pages)
    }

    func testOrdinaryRowsAreLaidOutAsBefore() {
        let table = CSVConverter.Table(rows: [["A", "B"]] + (1...30).map { ["\($0)", "value \($0)"] })
        let layout = CSVConverter.layout(table)
        XCTAssertEqual(CSVConverter.splitTallRows(table, layout).body.count, 30)
    }
}
