import PDFKit
import XCTest
@testable import Stitch

/// Ask AI after editing text: it must read the text as edited, and an answer kept from before the edit must not
/// be shown again as if it were about the edited pages. (A text edit replaces pages inside the viewer's
/// document, which keeps its object and its file URL: the edited pages live in a newer working copy.)
@MainActor
final class AIEditedTextTests: XCTestCase {
    var fx: Fixtures!
    private var documents: DocumentController?

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func window(_ url: URL) throws -> DocumentWindowController {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchAIEditedTextTests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        return DocumentWindowController(session: try EditSession(original: url, password: nil), prefs: prefs, documents: documents)
    }

    private func edit(_ c: DocumentWindowController, to text: String) async throws {
        let before = c.session.workingCopy
        let block = try XCTUnwrap(c.session.blocks(onPage: 0).first)
        c.session.commitText(text, for: block, editing: nil)
        let deadline = Date().addingTimeInterval(20)
        while c.session.workingCopy == before, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotEqual(c.session.workingCopy, before, "the edit was applied")
        try await Task.sleep(for: .milliseconds(50))
    }

    func testAskAIReadsTheEditedText() async throws {
        let c = try window(fx.textPDF("Lease.pdf", pages: 2, label: "Rent"))
        defer { c.close() }
        try await edit(c, to: "Rent is 1500 dollars")
        let url = try XCTUnwrap(c.aiSourceURL)
        let pages = await AIPages.read(url: url, password: nil)
        XCTAssertTrue(pages.first?.text.contains("1500") == true, pages.first?.text ?? "no pages")
    }

    func testAnAnswerFromBeforeAnEditIsNotReusedAndSaysSo() async throws {
        let c = try window(fx.textPDF("Lease.pdf", pages: 2, label: "Rent"))
        defer { c.close() }
        let shown = try XCTUnwrap(c.pdfView.document)
        c.ui.ai.start(.summarize, pageCount: 2, document: shown)
        c.ui.ai.answer = "Rent is unstated (p. 1)."
        c.ui.ai.phase = .done
        c.ui.ai.keep(document: shown)
        try await edit(c, to: "Rent is 1500 dollars")
        XCTAssertTrue(c.ui.ai.stale, "the answer shown is about the text before the edit")
        XCTAssertFalse(c.ui.ai.reuse(.summarize, document: try XCTUnwrap(c.pdfView.document)))
    }
}
