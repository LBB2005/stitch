import PDFKit
import XCTest
@testable import Stitch

/// F1, found with Find → Replace All: on a page whose /Rotate makes its text run sideways on screen, "Replaced 5
/// matches" left that page's text as it was. Lines were assumed to run left to right, so the removal band
/// covered a single letter and the new text was laid across a one-line column. Sideways text now isn't edited
/// in place: Edit Text says why, and Replace leaves it and says so.
@MainActor
final class SidewaysTextTests: XCTestCase {
    var fx: Fixtures!
    private var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    /// One page saying `text`; `turned` sets /Rotate 90 without turning the text, so it reads sideways.
    private func page(_ name: String, _ text: String, turned: Bool) throws -> URL {
        let flat = fx.url("flat-" + name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(flat as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        fx.draw(text, in: ctx, at: CGPoint(x: 72, y: 600), size: 14)
        ctx.endPDFPage()
        ctx.closePDF()
        guard turned else { return flat }
        let doc = try XCTUnwrap(PDFDocument(url: flat))
        doc.page(at: 0)?.rotation = 90
        let url = fx.url(name)
        XCTAssertTrue(doc.write(to: url))
        return url
    }

    private func window(_ url: URL) throws -> DocumentWindowController {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchSidewaysTextTests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        return DocumentWindowController(session: try EditSession(original: url, password: nil), prefs: prefs, documents: documents)
    }

    func testSidewaysTextIsMarked() throws {
        let upright = try EditSession(original: try page("Up.pdf", "The tenant pays rent", turned: false), password: nil)
        defer { upright.close() }
        XCTAssertEqual(upright.blocks(onPage: 0).map(\.sideways), [false])
        let turned = try EditSession(original: try page("Side.pdf", "The tenant pays rent", turned: true), password: nil)
        defer { turned.close() }
        XCTAssertEqual(turned.blocks(onPage: 0).map(\.sideways), [true])
    }

    func testReplaceAllLeavesSidewaysTextAndSaysSo() throws {
        let c = try window(try page("Side.pdf", "The tenant pays rent", turned: true))
        defer { c.close() }
        c.ui.find.query = "tenant"
        c.ui.find.replacement = "renter"
        c.refreshFind()
        XCTAssertEqual(c.ui.find.results.count, 1)
        c.replaceAll()
        XCTAssertTrue(c.session.textEdits.isEmpty, "nothing was half-edited")
        let toast = c.ui.toast?.text ?? ""
        XCTAssertFalse(toast.hasPrefix("Replaced 1"), toast)
        XCTAssertTrue(toast.contains("sideways"), toast)
    }

    func testReplaceLeavesSidewaysTextAndSaysSo() throws {
        let c = try window(try page("Side.pdf", "The tenant pays rent", turned: true))
        defer { c.close() }
        c.ui.find.query = "tenant"
        c.ui.find.replacement = "renter"
        c.refreshFind()
        c.replaceCurrent()
        XCTAssertTrue(c.session.textEdits.isEmpty)
        XCTAssertTrue((c.ui.toast?.text ?? "").contains("sideways"), c.ui.toast?.text ?? "no toast")
    }
}
