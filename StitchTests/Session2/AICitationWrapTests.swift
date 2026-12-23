import XCTest
@testable import Stitch

/// A page citation is one link and never breaks across lines ("(pp." at the end of one line, "1–5)" on the
/// next): its spaces don't break and its dash is joined to the numbers beside it.
final class AICitationWrapTests: XCTestCase {
    private func links(_ answer: String, pageCount: Int = 9) -> [String] {
        let text = AIAnswerText.displayed(answer, pageCount: pageCount)
        return text.runs.compactMap { run in run.link == nil ? nil : String(text[run.range].characters) }
    }

    func testACitationHasNoBreakableSpaceOrDash() {
        for cited in links("Rent is due on the 1st (pp. 1–5). Late fees apply (p. 3). See (pp. 2, 4) and (pages 6-7).") {
            XCTAssertFalse(cited.contains(" "), "breakable space in \(cited.debugDescription)")
            for dash in ["–", "-", "—"] where cited.contains(dash) {
                XCTAssertTrue(cited.contains("\u{2060}\(dash)\u{2060}"), "dash not joined in \(cited.debugDescription)")
            }
        }
        XCTAssertEqual(links("Due (p. 3).").first, "(p.\u{00A0}3)")
    }

    func testTheRestOfTheAnswerAndItsLinksAreUnchanged() {
        let text = AIAnswerText.displayed("Rent is due (pp. 1–5), then (p. 3).", pageCount: 9)
        let plain = String(text.characters)
        XCTAssertTrue(plain.hasPrefix("Rent is due ("), plain)
        XCTAssertTrue(plain.contains("), then ("), plain)
        let urls = text.runs.compactMap(\.link)
        XCTAssertEqual(urls.map(\.absoluteString), ["stitch-page://1", "stitch-page://3"])
    }
}
