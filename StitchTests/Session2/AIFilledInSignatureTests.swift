import XCTest
import PDFKit
@testable import Stitch

/// What to do's <filled_in> list names the pages with a signature or initials placed, only among pages being sent.
final class AIFilledInSignatureTests: XCTestCase {
    private func overlay(page: Int, initials: Bool = false) throws -> Overlay {
        let sig = try XCTUnwrap(Signature.typed("A. Person", fontName: "SnellRoundhand"))
        return Overlay(page: page, rect: CGRect(x: 80, y: 150, width: 200, height: 200 / sig.aspect), rotation: 0,
                       kind: initials ? .initials(sig) : .signature(sig))
    }

    func testSignaturesAndInitialsByDisplayPage() throws {
        let done = AIPages.done(in: nil, overlays: [try overlay(page: 0), try overlay(page: 2), try overlay(page: 1, initials: true)],
                                covers: [:], only: nil)
        XCTAssertEqual(done.signatures, [1, 3])
        XCTAssertEqual(done.initials, [2])
    }

    func testOnlyPagesBeingSent() throws {
        let done = AIPages.done(in: nil, overlays: [try overlay(page: 0), try overlay(page: 2), try overlay(page: 1, initials: true)],
                                covers: [:], only: [1, 2])
        XCTAssertEqual(done.signatures, [1], "page 3 isn't being sent")
        XCTAssertEqual(done.initials, [2])
    }
}
