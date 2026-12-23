import PDFKit
import XCTest
@testable import Stitch

/// Found by using the app (goal session 2):
/// - Sign on a To-Do spot with no signature saved opened the pad, then forgot the spot: nothing was signed.
///   Initial All and clicks on the page did the same.
/// - On a short "Sign here: ________" blank the signature ran over the "Date:" after it.
/// - A long sentence before "Sign here: ____" named the spot (or, past 40 characters, hid it).
@MainActor
final class SigningFlowTests: XCTestCase {
    var fx: Fixtures!
    /// Keeps the window's `DocumentController` alive (the controller holds it weakly).
    private var documents: DocumentController?

    override func setUpWithError() throws {
        fx = try Fixtures()
        SignatureStore.shared.deleteAll()
    }

    override func tearDown() {
        SignatureStore.shared.deleteAll()
        fx.cleanUp()
    }

    private func window(_ url: URL) throws -> DocumentWindowController {
        let prefs = Preferences(defaults: UserDefaults(suiteName: "StitchSigningFlowTests")!)
        prefs.saveFolder = fx.dir
        let documents = DocumentController(model: AppModel(prefs: prefs))
        self.documents = documents
        let session = try EditSession(original: url, password: nil)
        return DocumentWindowController(session: session, prefs: prefs, documents: documents)
    }

    private func page(_ name: String, lines: [String]) -> URL {
        let url = fx.url(name)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        ctx.beginPDFPage(nil)
        for (i, line) in lines.enumerated() {
            fx.draw(line, in: ctx, at: CGPoint(x: 72, y: 640 - CGFloat(i) * 60), size: 14)
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return url
    }

    private func close(_ c: DocumentWindowController) {
        if let sheet = c.window?.attachedSheet { c.window?.endSheet(sheet) }
        c.close()
    }

    /// Placing waits for Touch ID in a Task (skipped under tests); wait for it to land.
    private func waitFor(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(done(), what)
    }

    private var signature: Signature { Signature.typed("Sam Tester", fontName: "SnellRoundhand")! }

    func testSignOnATodoSpotSignsItOnceTheSignatureIsMade() async throws {
        let c = try window(page("Lease.pdf", lines: ["Tenant pays $1,450 per month. Sign here: ________  Date: ________"]))
        defer { close(c) }
        c.refreshTodo()
        let spot = try XCTUnwrap(c.ui.todo.first { $0.kind == .signature })

        c.fill(spot)
        XCTAssertNotNil(c.afterSignature, "with no signature saved, Sign asks for one first")
        XCTAssertTrue(c.session.overlays.isEmpty)

        c.signaturePadFinished(signature, initials: false, adding: false)
        XCTAssertNil(c.afterSignature)
        try await waitFor("the spot is signed once the signature is saved") { !c.session.overlays.isEmpty }
        let ov = try XCTUnwrap(c.session.overlays.first)
        guard case .signature = ov.kind else { return XCTFail("placed a \(ov.kind), not the signature") }
        XCTAssertEqual(ov.page, spot.page)
        XCTAssertTrue(ov.rect.intersects(spot.rect), "on the spot it was asked for, not mid-page")
        XCTAssertEqual(c.ui.todo.first { $0.kind == .signature }?.done, true)
    }

    func testCancellingThePadPlacesNothing() throws {
        let c = try window(page("Lease.pdf", lines: ["Sign here: ____________________"]))
        defer { close(c) }
        c.refreshTodo()
        c.fill(try XCTUnwrap(c.ui.todo.first { $0.kind == .signature }))
        c.signaturePadFinished(nil, initials: false, adding: false)
        XCTAssertNil(c.afterSignature)
        XCTAssertNil(SignatureStore.shared.signature)
        XCTAssertTrue(c.session.overlays.isEmpty)
    }

    func testInitialAllRunsOnceTheInitialsAreMade() async throws {
        let c = try window(page("Pages.pdf", lines: ["Initial here: ______", "Initial here: ______"]))
        defer { close(c) }
        c.refreshTodo()
        XCTAssertEqual(c.ui.todo.filter { $0.kind == .initials }.count, 2)

        c.initialAll()
        XCTAssertNotNil(c.afterSignature)
        c.signaturePadFinished(Signature.typed("ST", fontName: "SnellRoundhand")!, initials: true, adding: false)
        try await waitFor("both spots initialled") { c.session.overlays.count == 2 }
    }

    func testASignatureNeverRunsPastAShortBlank() async throws {
        try SignatureStore.shared.setSignature(signature, initials: false)
        let c = try window(page("Lease.pdf", lines: ["Sign here: ________  Date: ________"]))
        defer { close(c) }
        c.refreshTodo()
        let spot = try XCTUnwrap(c.ui.todo.first { $0.kind == .signature })
        c.fill(spot)
        try await waitFor("signed") { !c.session.overlays.isEmpty }
        let ov = try XCTUnwrap(c.session.overlays.first)
        XCTAssertLessThanOrEqual(ov.rect.maxX, spot.rect.maxX + 0.5, "the signature stays inside the blank, clear of \"Date:\"")
        XCTAssertGreaterThanOrEqual(ov.rect.minX, spot.rect.minX)
        XCTAssertGreaterThan(ov.rect.height, 8, "still readable")
    }

    func testALongSentenceBeforeTheBlankDoesNotHideOrNameTheSpot() {
        let line = TodoFinder.Line(text: "The deposit is held in trust by the landlord. Sign here: ________",
                                   rect: CGRect(x: 72, y: 600, width: 468, height: 16))
        let page = TodoFinder.Page(index: 0, bounds: CGRect(x: 0, y: 0, width: 612, height: 792), lines: [line], widgets: [])
        let found = TodoFinder.find(pages: [page], marks: [])
        XCTAssertEqual(found.map(\.kind), [.signature])
        XCTAssertEqual(found.first?.label, "Sign here")
    }

    func testLastClause() {
        XCTAssertEqual(TodoFinder.lastClause("Tenant pays $1,450.00 per month. Sign here: "), "Sign here: ")
        XCTAssertEqual(TodoFinder.lastClause("Signature"), "Signature")
        XCTAssertEqual(TodoFinder.lastClause("Version 1.5 signature"), "Version 1.5 signature")
        XCTAssertEqual(TodoFinder.lastClause("Done? Initials"), "Initials")
    }
}
