import XCTest
@testable import Stitch

/// Initial All stamped your initials into "Initial deposit: $____", "Initial term ____ months" and the
/// landlord's initials box, and To-Do took "Signed this ____ day of" for a signature spot.
final class TodoKindsTests: XCTestCase {
    private func kind(_ label: String) -> TodoItem.Kind? { TodoFinder.kind(ofLabel: label) }

    func testInitialAsAnAdjectiveIsntAnInitialsSpot() {
        XCTAssertNil(kind("Initial deposit: $"))
        XCTAssertNil(kind("Initial term of this lease"))
        XCTAssertNil(kind("Initial payment"))
    }

    func testRealInitialsLabelsStillCount() {
        for label in ["Initials", "Initials:", "Tenant initials", "Initial here", "Initial", "Please initial", "INITIALS"] {
            XCTAssertEqual(kind(label), .initials, label)
        }
    }

    func testSignedThisDayIsntASignatureSpot() {
        XCTAssertNil(kind("Signed this"))
        XCTAssertNil(kind("Signed on"))
    }

    func testRealSignatureLabelsStillCount() {
        for label in ["Signature", "Tenant signature", "Sign here", "Sign", "Signed", "Signed by", "Signed:"] {
            XCTAssertEqual(kind(label), .signature, label)
        }
    }

    func testASignatureDateIsADate() {
        XCTAssertEqual(kind("Signature date"), .date)
        XCTAssertEqual(kind("Date signed"), .date)
    }

    func testInitialAllLeavesOtherPeoplesBoxes() {
        func spot(_ label: String, done: Bool = false) -> TodoItem {
            TodoItem(kind: .initials, page: 0, rect: .zero, label: label, done: done, fieldName: nil)
        }
        let spots = [spot("Tenant initials"), spot("Landlord initials"), spot("Initials"), spot("Witness initials"),
                     spot("Initials", done: true)]
        XCTAssertEqual(TodoFinder.initialAllSpots(spots).map(\.label), ["Tenant initials", "Initials"])
    }
}
