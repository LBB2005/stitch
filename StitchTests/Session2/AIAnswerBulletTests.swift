import XCTest
@testable import Stitch

/// The answer comes back with "- " bullets (the prompt asks for them); the panel shows them as "•".
final class AIAnswerBulletTests: XCTestCase {
    func testBulletsShowAsDotsAndCitationsStillLink() {
        let text = "Dates:\n- Rent due (p. 1).\n  * Late fee after the 5th (p. 2).\nA - B stays."
        let linked = AIAnswerText.linked(text, pageCount: 2)
        XCTAssertEqual(String(linked.characters), "Dates:\n• Rent due (p. 1).\n  • Late fee after the 5th (p. 2).\nA - B stays.")
        let links = linked.runs.compactMap { run in run.link.map { _ in String(linked[run.range].characters) } }
        XCTAssertEqual(links, ["(p. 1)", "(p. 2)"])
    }
}
