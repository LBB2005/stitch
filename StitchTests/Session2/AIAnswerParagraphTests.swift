import XCTest
@testable import Stitch

/// The answer is drawn paragraph by paragraph so a bullet's wrapped lines hang under its text, not its marker.
final class AIAnswerParagraphTests: XCTestCase {
    func testBulletsNumbersAndIndentsBecomeParagraphs() {
        let answer = "Dates:\n- Rent due (p. 1).\n  * Late fee (p. 2).\n\n1. Sign it (p. 3).\n12) Send it.\nA - B stays."
        let ps = AIAnswerText.paragraphs(answer)
        XCTAssertEqual(ps.map(\.text), ["Dates:", "Rent due (p. 1).", "Late fee (p. 2).", "", "Sign it (p. 3).",
                                        "Send it.", "A - B stays."])
        XCTAssertEqual(ps.map(\.marker), [nil, "•", "•", nil, "1.", "12)", nil])
        XCTAssertEqual(ps.map(\.level), [0, 0, 1, 0, 0, 0, 0])
    }

    func testAYearOrAmountAtTheStartIsNotANumber() {
        XCTAssertEqual(AIAnswerText.paragraphs("2027. The lease ends.").map(\.marker), [nil])
        XCTAssertEqual(AIAnswerText.paragraphs("1.5 times the rent.").map(\.marker), [nil])
    }
}
