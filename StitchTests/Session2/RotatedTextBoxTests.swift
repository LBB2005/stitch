import PDFKit
import XCTest
@testable import Stitch

/// L6: on a page shown turned 90° or 270°, a new text box opened with the click three quarters of the way
/// down it instead of a quarter (where its first line is), so it appeared to jump up from where you clicked.
@MainActor
final class RotatedTextBoxTests: XCTestCase {
    var fx: Fixtures!
    private var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func window(rotation: Int) throws -> DocumentWindowController {
        let doc = PDFDocument(url: fx.textPDF("Plain.pdf", pages: 1, label: "Turned"))!
        doc.page(at: 0)!.rotation = rotation
        let url = fx.url("Turned \(rotation).pdf")
        XCTAssertTrue(doc.write(to: url))
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchRotatedTextBoxTests")!)
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        return DocumentWindowController(session: try EditSession(original: url, password: nil), prefs: prefs,
                                        documents: documents)
    }

    /// Where the click sits in the new box, as the page is shown: (from its left, from its top), 0...1.
    private func clickInBox(rotation: Int) throws -> CGPoint {
        let c = try window(rotation: rotation)
        defer { c.close() }
        let click = CGPoint(x: 300, y: 400)
        c.placeTextBox(page: 0, at: click, select: false)
        let r = try XCTUnwrap(c.session.overlays.last).rect
        return switch rotation {
        // Shown turned 90°: left = user minY, top = user minX.
        case 90: CGPoint(x: (click.y - r.minY) / r.height, y: (click.x - r.minX) / r.width)
        // Shown turned 270°: left = user maxY, top = user maxX.
        case 270: CGPoint(x: (r.maxY - click.y) / r.height, y: (r.maxX - click.x) / r.width)
        // Upright: left = user minX, top = user maxY.
        default: CGPoint(x: (click.x - r.minX) / r.width, y: (r.maxY - click.y) / r.height)
        }
    }

    func testTheClickIsAtTheFirstLineOnEveryTurn() throws {
        for rotation in [0, 90, 270] {
            let p = try clickInBox(rotation: rotation)
            XCTAssertEqual(p.x, 0, accuracy: 0.001, "\(rotation)°: the box starts at the click")
            XCTAssertEqual(p.y, 0.25, accuracy: 0.001, "\(rotation)°: the click is a quarter of the way down")
        }
    }
}
