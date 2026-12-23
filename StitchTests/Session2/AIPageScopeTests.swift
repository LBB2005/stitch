import XCTest
@testable import Stitch

/// Asking about some pages (selected in the Pages panel): only those pages are read and sent, the prompt says
/// which pages of how many, kept answers are kept per set of pages, and a rearranged document drops the choice.
final class AIPageScopeTests: XCTestCase {
    var fx: Fixtures!

    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    func testOnlyTheChosenPagesAreRead() async {
        let url = fx.textPDF("Five.pdf", pages: 5, label: "Lease")
        let pages = await AIPages.read(url: url, password: nil, only: [2, 4])
        XCTAssertEqual(pages.map(\.number), [2, 4])
        XCTAssertTrue(pages.first?.text.contains("page 2") == true, pages.first?.text ?? "")
    }

    func testThePromptSaysWhichPagesOfHowMany() {
        let pages = [AIAnalysis.Page(number: 2, text: "Rent"), AIAnalysis.Page(number: 3, text: "Deposit")]
        let scoped = AIAnalysis.prepare(.summarize, title: "Lease", pages: pages, scopedFrom: 5)
        XCTAssertTrue(scoped.prompt.contains("Only pages 2, 3 of this 5-page document are included"), scoped.prompt)
        XCTAssertFalse(AIAnalysis.prepare(.summarize, title: "Lease", pages: pages).prompt.contains("Only pages"))
        XCTAssertFalse(AIAnalysis.prepare(.summarize, title: "Lease", pages: pages, scopedFrom: 2).prompt.contains("Only pages"),
                       "every page is included")
    }

    func testKeptAnswersAreKeptPerSetOfPages() {
        let document = NSObject()
        var state = AIState()
        state.scope = [2, 3]
        state.start(.summarize, pageCount: 5, document: document)
        state.answer = "Pages 2 and 3 (p. 2)."
        state.phase = .done
        state.keep(document: document)
        XCTAssertFalse(state.reuse(.summarize, document: document, scope: nil), "the whole PDF is another question")
        XCTAssertFalse(state.reuse(.summarize, document: document, scope: [2]))
        XCTAssertTrue(state.reuse(.summarize, document: document, scope: [2, 3]))
    }

    func testARearrangedDocumentDropsTheChosenPages() {
        let document = NSObject(), rearranged = NSObject()
        var state = AIState()
        state.scope = [2, 3]
        state.start(.summarize, pageCount: 5, document: document)
        state.viewerShows(document)
        XCTAssertEqual(state.scope, [2, 3], "the same document keeps them")
        state.viewerShows(rearranged)
        XCTAssertNil(state.scope, "page numbers changed")
    }
}
