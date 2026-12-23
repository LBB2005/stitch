import XCTest
@testable import Stitch

/// In a comparison, "(other p. N)" cites the other PDF: it links to that PDF's page (switching to its tab), only for
/// pages of it that were sent, and never counts as a page of this one.
final class AIOtherCitationTests: XCTestCase {
    private let answer = "Rent is $1,350 (other p. 2), up from $1,200 (p. 1); notice moved (other pp. 3–4). Not (other p. 9)."

    func testOtherCitationsAreFoundForSentPages() {
        let cited = AIAnalysis.otherCitations(in: answer, pages: [1, 2, 3, 4])
        XCTAssertEqual(cited.map(\.pages), [[2], [3, 4]], "page 9 wasn't sent")
        XCTAssertEqual(cited.map { String(answer[$0.range]) }, ["(other p. 2)", "(other pp. 3–4)"])
        XCTAssertEqual(AIAnalysis.citations(in: answer, pageCount: 5).map(\.pages), [[1]], "this PDF's are unchanged")
    }

    func testTheyLinkToTheOtherPDF() {
        let linked = AIAnswerText.linked(answer, pageCount: 5, otherPages: [1, 2, 3, 4])
        let links = linked.runs.compactMap { run in run.link.map { ($0.absoluteString, String(linked[run.range].characters)) } }
        XCTAssertEqual(links.map(\.0), ["stitch-other-page://2", "stitch-page://1", "stitch-other-page://3"])
        XCTAssertEqual(links.map(\.1), ["(other p. 2)", "(p. 1)", "(other pp. 3–4)"])
        XCTAssertEqual(String(linked.characters), answer, "the characters are unchanged")
    }

    func testNoComparisonNoOtherLinks() {
        let linked = AIAnswerText.linked(answer, pageCount: 5)
        XCTAssertEqual(linked.runs.compactMap(\.link).map(\.absoluteString), ["stitch-page://1"])
    }

    func testTheyStayOnOneLine() {
        let shown = AIAnswerText.displayed(answer, pageCount: 5, otherPages: [3, 4])
        let other = shown.runs.first { $0.link?.absoluteString == "stitch-other-page://3" }
        let text = other.map { String(shown[$0.range].characters) } ?? ""
        XCTAssertFalse(text.contains(" "), "no breaking spaces in \(text)")
    }
}
