import PDFKit
import XCTest
@testable import Stitch

/// Found by using the app (goal session 2): typing in one of the PDF's own form fields changed the page,
/// but its Pages thumbnail kept showing the field empty until something else redrew it.
@MainActor
final class FormThumbnailTests: XCTestCase {
    var fx: Fixtures!
    private var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func window(_ url: URL) throws -> DocumentWindowController {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchFormThumbnailTests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        return DocumentWindowController(session: try EditSession(original: url, password: nil), prefs: prefs,
                                        documents: documents)
    }

    func testEditingAFieldRedrawsOnlyThatPagesThumbnail() throws {
        let c = try window(fx.formPDF("Form.pdf", pages: 2))
        defer { c.close() }
        c.window?.layoutIfNeeded()
        c.pdfView.layoutDocumentView()
        let pages = (0..<2).map { c.ui.shownPlan.slot(at: $0)!.id }
        let before = pages.map(c.thumbnails.version)
        // A stand-in for PDFKit's field editor, over the first field on page 1.
        let page = try XCTUnwrap(c.pdfView.document?.page(at: 0))
        c.pdfView.go(to: page)
        let spot = c.pdfView.convert(CGPoint(x: 100, y: 611), from: page)
        let field = NSView(frame: CGRect(x: spot.x - 20, y: spot.y - 8, width: 40, height: 16))
        c.pdfView.addSubview(field)
        c.formFieldEdited(field)
        XCTAssertEqual(c.thumbnails.version(pages[0]), before[0] + 1, "page 1's thumbnail is drawn again")
        XCTAssertEqual(c.thumbnails.version(pages[1]), before[1], "page 2's is left alone")
    }
}
