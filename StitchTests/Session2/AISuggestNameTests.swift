import XCTest
@testable import Stitch

/// "Suggest a name": Claude reads the PDF and proposes a file name ("Lease – 1200 Figueroa St – 2027"), offered
/// with a Rename button. Whatever it replies is cleaned before it can become a file name.
final class AISuggestNameTests: XCTestCase {
    func testTheRequestAsksForOneLineWithNoExtension() {
        let request = AIAnalysis.Request.suggestName
        XCTAssertEqual(request.title, "Suggested name")
        XCTAssertTrue(request.instruction.contains("name only"), request.instruction)
        XCTAssertTrue(request.instruction.contains("no file extension"), request.instruction)
    }

    func testTheReplyIsCleaned() {
        XCTAssertEqual(AIAnalysis.suggestedName("\"Lease – 1200 Figueroa St – 2027.pdf\""), "Lease – 1200 Figueroa St – 2027")
        XCTAssertEqual(AIAnalysis.suggestedName("Name: Tax Return 2025"), "Tax Return 2025")
        XCTAssertEqual(AIAnalysis.suggestedName("`W-2 2025`"), "W-2 2025")
        XCTAssertEqual(AIAnalysis.suggestedName("Lease 2027 (p. 1)"), "Lease 2027")
        XCTAssertEqual(AIAnalysis.suggestedName("Lease 2027 (pp. 1–3)."), "Lease 2027")
        XCTAssertEqual(AIAnalysis.suggestedName("Here's a name:\n\nRental Lease 2027\n\nIt says what the file is."),
                       "Rental Lease 2027", "the first line that isn't a lead-in")
        XCTAssertEqual(AIAnalysis.suggestedName("- Invoice 4471  from   Acme"), "Invoice 4471 from Acme")
    }

    func testNothingUnsafeOrEmptyComesThrough() {
        let sneaky = AIAnalysis.suggestedName("../../Library/LaunchAgents/evil")
        XCTAssertNotNil(sneaky)
        XCTAssertFalse(sneaky?.contains("/") ?? true, sneaky ?? "")
        XCTAssertFalse(sneaky?.hasPrefix(".") ?? true, sneaky ?? "")
        XCTAssertFalse(AIAnalysis.suggestedName("Report\u{0}\u{7} 2027")?.contains("\u{0}") ?? true)
        XCTAssertNil(AIAnalysis.suggestedName(""))
        XCTAssertNil(AIAnalysis.suggestedName("  \n \"\" "))
        XCTAssertNil(AIAnalysis.suggestedName("…"), "no letter or number")
    }

    func testALongNameIsCutAtAWord() throws {
        let long = Array(repeating: "Agreement", count: 20).joined(separator: " ")
        let name = try XCTUnwrap(AIAnalysis.suggestedName(long))
        XCTAssertLessThanOrEqual(name.count, 80)
        XCTAssertTrue(name.hasSuffix("Agreement"), name)
    }
}
