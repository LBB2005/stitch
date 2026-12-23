import PDFKit
import XCTest
@testable import Stitch

/// Merging copied pages into a new PDF and wrote one bookmark per file, or none for a single file: a thesis's
/// or manual's own chapters were gone after a merge, Shrink or OCR, with no message.
final class KeepBookmarksTests: XCTestCase {
    /// Three pages with bookmarks "1 Introduction", "2 Method" (with "2.1 Sample" under it), "3 Results".
    private func thesis(_ fx: Fixtures) throws -> URL {
        let doc = try XCTUnwrap(PDFDocument(url: fx.textPDF("Thesis-plain.pdf", pages: 3, label: "Thesis")))
        let root = PDFOutline()
        for (i, title) in ["1 Introduction", "2 Method", "3 Results"].enumerated() {
            let item = PDFOutline()
            item.label = title
            item.destination = PDFDestination(page: try XCTUnwrap(doc.page(at: i)), at: CGPoint(x: 0, y: 792))
            if i == 1 {
                let sub = PDFOutline()
                sub.label = "2.1 Sample"
                sub.destination = PDFDestination(page: try XCTUnwrap(doc.page(at: 1)), at: CGPoint(x: 0, y: 400))
                item.insertChild(sub, at: 0)
            }
            root.insertChild(item, at: i)
        }
        doc.outlineRoot = root
        let url = fx.url("Thesis.pdf")
        try PDFTools.save(doc, to: url)
        return url
    }

    private func merge(_ urls: [URL], keep: ((URL, Int) -> Bool)? = nil, fx: Fixtures) async throws -> PDFDocument {
        let files = urls.compactMap(InputFile.load)
        let work = fx.dir.appendingPathComponent("work-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let (prepared, _) = try await Pipeline.prepare(files, workDir: work) { _ in }
        let pages = files.flatMap { f in
            (0..<(f.pageCount ?? 1)).filter { keep?(f.url, $0) ?? true }.map { PageRef(fileID: f.id, index: $0) }
        }
        let options = JobOptions(ocr: false, shrink: false, targetBytes: 30_000_000, stripLocation: false,
                                 folder: fx.dir, baseName: "Out \(UUID().uuidString.prefix(4))")
        let result = try Pipeline.merge(pages: pages, sources: prepared, options: options, workDir: work, skipped: []) { _ in }
        return try XCTUnwrap(PDFDocument(url: try XCTUnwrap(result.outputs.first)))
    }

    private func tree(_ item: PDFOutline?, in doc: PDFDocument) -> [String] {
        guard let item else { return [] }
        return (0..<item.numberOfChildren).flatMap { i -> [String] in
            guard let child = item.child(at: i) else { return [] }
            let page = child.destination?.page.map { doc.index(for: $0) } ?? -1
            return ["\(child.label ?? "") → \(page)"] + tree(child, in: doc).map { "  " + $0 }
        }
    }

    func testOneFileKeepsItsOwnBookmarks() async throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let out = try await merge([try thesis(fx)], fx: fx)
        XCTAssertEqual(tree(out.outlineRoot, in: out),
                       ["1 Introduction → 0", "2 Method → 1", "  2.1 Sample → 1", "3 Results → 2"])
    }

    func testMergedFilesNestTheirBookmarksUnderTheirOwnEntry() async throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let appendix = fx.textPDF("Appendix.pdf", pages: 1, label: "Appendix")
        let out = try await merge([try thesis(fx), appendix], fx: fx)
        XCTAssertEqual(tree(out.outlineRoot, in: out), [
            "Thesis → 0", "  1 Introduction → 0", "  2 Method → 1", "    2.1 Sample → 1", "  3 Results → 2",
            "Appendix → 3",
        ])
    }

    func testABookmarkToALeftOutPageIsDropped() async throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let src = try thesis(fx)
        let out = try await merge([src], keep: { _, page in page != 1 }, fx: fx)
        XCTAssertEqual(tree(out.outlineRoot, in: out), ["1 Introduction → 0", "3 Results → 1"])
    }
}
