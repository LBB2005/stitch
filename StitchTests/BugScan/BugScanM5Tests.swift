import PDFKit
import XCTest
@testable import Stitch

/// M5: To-Do read a rotated page's lines in user space as if they ran along +x with "above" meaning +y, so on
/// a /Rotate 90 page "Signature: ________" came back as the whole line, a few points tall, and To-Do Sign put
/// the signature over the label.
@MainActor
final class BugScanM5Tests: XCTestCase {
    var fx: Fixtures!
    /// Keeps the window's `DocumentController` alive (the controller holds it weakly).
    private var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func window(_ url: URL) throws -> DocumentWindowController {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchBugScanM5Tests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        let session = try EditSession(original: url, password: nil)
        return DocumentWindowController(session: session, prefs: prefs, documents: documents)
    }

    /// One page reading "Signature: ________" at (72, 300) as shown (y up). `rotated` stores the text sideways
    /// on a portrait page with /Rotate 90, so it shows upright on a landscape page.
    private func signaturePDF(_ name: String, rotated: Bool) -> URL {
        let url = fx.url(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        if rotated {
            ctx.translateBy(x: 612, y: 0)
            ctx.rotate(by: .pi / 2)
        }
        fx.draw("Signature: ________", in: ctx, at: CGPoint(x: 72, y: 300), size: 14)
        ctx.endPDFPage()
        ctx.closePDF()
        if rotated, let doc = PDFDocument(url: url) {
            doc.page(at: 0)?.rotation = 90
            doc.write(to: url)
        }
        return url
    }

    /// The signature spot as it appears on screen (y up, origin at the shown page's bottom-left).
    private func shownSignatureSpot(_ url: URL) throws -> CGRect {
        let c = try window(url)
        defer { c.close() }
        c.refreshTodo()
        let spot = try XCTUnwrap(c.ui.todo.first { $0.kind == .signature }, "a signature spot: \(c.ui.todo)")
        let page = try XCTUnwrap(c.pdfView.document?.page(at: 0))
        let toUpright = PageGeometry.uprightTransform(for: page.bounds(for: .cropBox), rotation: page.rotation).inverted()
        return spot.rect.applying(toUpright)
    }

    func testUnrotatedSignatureSpotSitsOnTheUnderscores() throws {
        let spot = try shownSignatureSpot(signaturePDF("Upright.pdf", rotated: false))
        XCTAssertEqual(spot.height, 28, accuracy: 0.5, "\(spot)")
        XCTAssertGreaterThan(spot.minX, 120, "the spot starts after the label: \(spot)")
    }

    /// The same line on a /Rotate 90 page gives the same spot as shown: on the underscores, 28 pt tall.
    func testRotatedSignatureSpotMatchesTheUprightOne() throws {
        let upright = try shownSignatureSpot(signaturePDF("Upright.pdf", rotated: false))
        let rotated = try shownSignatureSpot(signaturePDF("Rotated.pdf", rotated: true))
        XCTAssertEqual(rotated.height, 28, accuracy: 0.5, "spot on the rotated page as shown: \(rotated)")
        XCTAssertGreaterThan(rotated.minX, 120, "the spot covers the label: \(rotated)")
        XCTAssertEqual(rotated.minX, upright.minX, accuracy: 2, "rotated \(rotated) vs upright \(upright)")
        XCTAssertEqual(rotated.minY, upright.minY, accuracy: 2, "rotated \(rotated) vs upright \(upright)")
        XCTAssertEqual(rotated.width, upright.width, accuracy: 2, "rotated \(rotated) vs upright \(upright)")
    }
}
