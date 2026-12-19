import PDFKit
import XCTest
@testable import Stitch

/// M7: links between pages that the shrink step put back pointed nowhere (macOS 27 PDFKit wrote them as
/// `/Dest [ /#23233 … ]`, "Go to page (null)"), links on rotated pages were skipped, and a link's target
/// point ignored the crop box's origin.
final class BugScanM7Tests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    /// For each page, the page every link on it goes to (nil when it goes nowhere).
    private func linkTargets(_ doc: PDFDocument) -> [[Int?]] {
        (0..<doc.pageCount).map { index in
            (doc.page(at: index)?.annotations ?? []).filter { $0.type == "Link" }.map { link in
                link.destination?.page.map { doc.index(for: $0) }
            }
        }
    }

    /// Every link's /Dest (or GoTo action's /D) in the written file, read with CoreGraphics so PDFKit
    /// can't answer from memory: true when its first element is a page dictionary.
    private func destinationsArePages(_ url: URL) throws -> [Bool] {
        let cg = try XCTUnwrap(CGPDFDocument(url as CFURL))
        var found: [Bool] = []
        for p in 1...cg.numberOfPages {
            guard let dict = cg.page(at: p)?.dictionary else { continue }
            var annots: CGPDFArrayRef?
            guard CGPDFDictionaryGetArray(dict, "Annots", &annots), let annots else { continue }
            for i in 0..<CGPDFArrayGetCount(annots) {
                var annot: CGPDFDictionaryRef?
                guard CGPDFArrayGetDictionary(annots, i, &annot), let annot else { continue }
                var subtype: UnsafePointer<CChar>?
                guard CGPDFDictionaryGetName(annot, "Subtype", &subtype), let subtype, String(cString: subtype) == "Link"
                else { continue }
                var dest: CGPDFArrayRef?
                if !CGPDFDictionaryGetArray(annot, "Dest", &dest) {
                    var action: CGPDFDictionaryRef?
                    if CGPDFDictionaryGetDictionary(annot, "A", &action), let action {
                        _ = CGPDFDictionaryGetArray(action, "D", &dest)
                    }
                }
                var target: CGPDFDictionaryRef?
                found.append(dest.map { CGPDFArrayGetDictionary($0, 0, &target) } ?? false)
            }
        }
        return found
    }

    func testShrunkLinksBetweenPagesStillGoToTheirPages() throws {
        // Three pages, each linking to all three ("table of contents" on every page). Page 1 is turned a
        // quarter; page 2 is cropped so its crop box starts at (0, 40).
        let src = fx.linkedPDF("Linked.pdf", pages: 3)
        let doc = try XCTUnwrap(PDFDocument(url: src))
        doc.page(at: 1)?.rotation = 90
        doc.page(at: 2)?.setBounds(CGRect(x: 0, y: 40, width: 612, height: 700), for: .cropBox)
        let fixture = fx.url("Linked-turned-cropped.pdf")
        try PDFTools.save(doc, to: fixture)
        let check = try XCTUnwrap(PDFDocument(url: fixture))
        XCTAssertEqual(linkTargets(check), Array(repeating: [0, 1, 2], count: 3), "fixture's links are broken")
        XCTAssertEqual(check.page(at: 1)?.rotation, 90)

        let out = fx.url("Linked-shrunk.pdf")
        try PDFShrinker.render(fixture, step: PDFShrinker.ladder[2], to: out)

        let shrunk = try XCTUnwrap(PDFDocument(url: out))
        XCTAssertEqual(shrunk.pageCount, 3)
        // Every link, including the ones on the turned page, goes to its page.
        XCTAssertEqual(linkTargets(shrunk), Array(repeating: [0, 1, 2], count: 3))
        // In the file itself each target is a page object, not a broken name.
        let written = try destinationsArePages(out)
        XCTAssertEqual(written.count, 9)
        XCTAssertTrue(written.allSatisfy { $0 }, "some links' /Dest isn't a page: \(written)")

        // The link to the cropped page lands where it did: (5, 700) in the original is (5, 660) once the
        // crop box's origin (0, 40) is moved to (0, 0).
        let toCropped = try XCTUnwrap(shrunk.page(at: 0)?.annotations.first {
            $0.type == "Link" && $0.destination?.page.map { shrunk.index(for: $0) } == 2
        })
        let point = try XCTUnwrap(toCropped.destination?.point)
        XCTAssertEqual(point.x, 5, accuracy: 0.5)
        XCTAssertEqual(point.y, 660, accuracy: 0.5)
    }
}
