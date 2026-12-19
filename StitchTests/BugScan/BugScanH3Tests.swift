import PDFKit
import XCTest
@testable import Stitch

/// H3: merged PDFs had no bookmarks on macOS 27 (PDFKit dropped an outline set on a document loaded from disk).
final class BugScanH3Tests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    func testMergedPDFHasOneBookmarkPerFileAtItsFirstPage() async throws {
        let a = fx.textPDF("Alpha.pdf", pages: 2, label: "Alpha")
        let b = fx.textPDF("Beta.pdf", pages: 3, label: "Beta")
        let files = [a, b].compactMap(InputFile.load)
        XCTAssertEqual(files.count, 2)

        let out = fx.dir.appendingPathComponent("out", isDirectory: true)
        let work = fx.dir.appendingPathComponent("work", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

        let (prepared, _) = try await Pipeline.prepare(files, workDir: work) { _ in }
        let pages = files.compactMap { prepared[$0.id] }
            .flatMap { p in (0..<p.pageCount).map { PageRef(fileID: p.fileID, index: $0) } }
        // Shrink off: the plain merge path, the one the scan saw lose its bookmarks.
        let options = JobOptions(ocr: false, shrink: false, targetBytes: 30_000_000, stripLocation: true,
                                 folder: out, baseName: "Merged")
        let result = try Pipeline.merge(pages: pages, sources: prepared, options: options,
                                        workDir: work, skipped: []) { _ in }

        // Read the written file back with CoreGraphics too, so PDFKit can't be answering from memory.
        let url = try XCTUnwrap(result.outputs.first)
        let cg = try XCTUnwrap(CGPDFDocument(url as CFURL))
        let catalog = try XCTUnwrap(cg.catalog)
        var outlines: CGPDFDictionaryRef?
        XCTAssertTrue(CGPDFDictionaryGetDictionary(catalog, "Outlines", &outlines), "the merged file has no /Outlines")

        let merged = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(merged.pageCount, 5)
        let root = try XCTUnwrap(merged.outlineRoot, "no bookmarks in the merged PDF")
        XCTAssertEqual(root.numberOfChildren, 2)
        let labels = (0..<root.numberOfChildren).map { root.child(at: $0)?.label }
        XCTAssertEqual(labels, ["Alpha", "Beta"])
        let targets = (0..<root.numberOfChildren).map { root.child(at: $0)?.destination?.page.map { merged.index(for: $0) } }
        XCTAssertEqual(targets, [0, 2])
    }
}
