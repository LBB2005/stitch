import XCTest
@testable import Stitch

/// The Ask AI panel's text: page references become links, and "What was sent" says what left the Mac.
final class AIAnswerTextTests: XCTestCase {
    func testPageReferencesBecomeLinksToTheirPage() {
        let text = "Rent is $1,200 (p. 1). It ends February 2028 (pp. 2–3). See also (p. 9)."
        let linked = AIAnswerText.linked(text, pageCount: 3)
        let links = linked.runs.compactMap { run -> (String, URL)? in
            run.link.map { (String(linked[run.range].characters), $0) }
        }
        XCTAssertEqual(links.map(\.0), ["(p. 1)", "(pp. 2–3)"], "a page past the end isn't a link")
        XCTAssertEqual(links.map(\.1.absoluteString), ["stitch-page://1", "stitch-page://2"])
        XCTAssertEqual(String(linked.characters), text, "the words are unchanged")
    }

    func testLinksLandRightAfterEmojiAndAccents() {
        let text = "Café 👍🏽 rent (p. 2)"
        let linked = AIAnswerText.linked(text, pageCount: 2)
        let link = linked.runs.first { $0.link != nil }.map { String(linked[$0.range].characters) }
        XCTAssertEqual(link, "(p. 2)")
    }

    func testWhatWasSentNamesPagesAndWhatWasLeftOut() {
        let sent = AIAnalysis.Prepared(prompt: "", sentPages: [1, 2, 3, 5], emptyPages: [4], cutPages: [], characters: 12_345)
        let text = AIAnswerText.describe(sent)
        XCTAssertTrue(text.contains("pages 1–3, 5"), text)
        XCTAssertTrue(text.contains("12,345 characters"), text)
        XCTAssertTrue(text.contains("Anthropic"), text)
        XCTAssertTrue(text.contains("Page 4 has no text"), text)
    }
}
