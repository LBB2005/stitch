import XCTest
@testable import Stitch

/// M9: Find matches on the text with ligatures expanded ("ﬁ" reads as "fi"), but Replace swapped out every
/// original character a match touched. A match that starts or ends partway through a ligature replaced the
/// whole ligature, so its other letters were lost: "ﬁsh market", "ish" → "ash" gave "ash market".
/// These run the same `FindReplace` calls `replaceCurrent` and `replaceAll` make on a block's text.
final class BugScanM9Tests: XCTestCase {
    /// The match ends inside a ligature's letters ("ﬁ" = "f" + "i"): the "f" before it stays.
    func testMatchStartingInsideALigatureKeepsItsFirstLetters() {
        XCTAssertEqual(FindReplace.replace("ish", with: "ash", in: "ﬁsh market", occurrence: 0, caseSensitive: false),
                       "fash market")
        XCTAssertEqual(FindReplace.replaceAll("ish", with: "ash", in: "ﬁsh market", caseSensitive: false).text,
                       "fash market")
    }

    /// The match ends inside a ligature ("ﬃ" = "f" + "f" + "i"): the "fi" after it stays.
    func testMatchEndingInsideALigatureKeepsItsLastLetters() {
        XCTAssertEqual(FindReplace.replace("of", with: "for", in: "oﬃce", occurrence: 0, caseSensitive: false),
                       "forfice")
        XCTAssertEqual(FindReplace.replaceAll("of", with: "for", in: "oﬃce", caseSensitive: false).text,
                       "forfice")
    }

    /// Two matches inside one ligature ("ﬀ", "f" twice): each is replaced, nothing is lost.
    func testTwoMatchesInsideOneLigatureBothReplaced() {
        let all = FindReplace.replaceAll("f", with: "p", in: "eﬀort", caseSensitive: true)
        XCTAssertEqual(all.text, "epport")
        XCTAssertEqual(all.count, 2)
    }

    /// Whole ligatures still match and replace as before.
    func testWholeLigatureStillReplaced() {
        XCTAssertEqual(FindReplace.replace("five", with: "ten", in: "in ﬁve days", occurrence: 0, caseSensitive: false),
                       "in ten days")
        XCTAssertEqual(FindReplace.replace("office", with: "desk", in: "the oﬃce", occurrence: 0, caseSensitive: false),
                       "the desk")
    }
}
