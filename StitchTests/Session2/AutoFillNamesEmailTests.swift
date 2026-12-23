import XCTest
@testable import Stitch

/// Fill My Info put your email into "Home Mailing Address" ("home mailing" joined reads "…email…"), and only
/// your first name into "First and Last Name" or "Name (Last, First, MI)". Also: "Bank Name" got your name,
/// "Unit Price" your apartment number, and a one-box "City, State, ZIP" only your ZIP.
final class AutoFillNamesEmailTests: XCTestCase {
    private func v(_ name: String) -> AutoFill.Verdict { AutoFill.verdict(name) }

    func testAMailingAddressIsAnAddress() {
        for name in ["Home Mailing Address", "Office Mailing Address", "Residence Mailing Address", "homeMailingAddress"] {
            XCTAssertEqual(v(name), .item(.street), name)
        }
    }

    func testEmailFieldsAreStillEmail() {
        for name in ["Email", "E-mail", "Email Address", "homeEmail", "youremailaddress", "School Email"] {
            XCTAssertEqual(v(name), .item(.email), name)
        }
    }

    func testAFieldAskingForFirstAndLastGetsTheFullName() {
        XCTAssertEqual(v("First and Last Name"), .item(.fullName))
        XCTAssertEqual(v("Full Name (First Last)"), .item(.fullName))
    }

    func testAFieldAskingForLastNameFirstIsLeftAlone() {
        XCTAssertEqual(v("Name (Last, First, MI)"), .excluded)
        XCTAssertEqual(v("NAME (Last, First, Middle Initial)"), .excluded)
        XCTAssertEqual(v("Last Name, First Name"), .excluded)
    }

    func testSeparateNameFieldsAreUnchanged() {
        XCTAssertEqual(v("First Name"), .item(.firstName))
        XCTAssertEqual(v("Last Name"), .item(.lastName))
        XCTAssertEqual(v("Name"), .item(.fullName))
    }

    func testOtherMisfires() {
        XCTAssertEqual(v("Bank Name"), .excluded)
        XCTAssertNotEqual(v("Unit Price"), .item(.street2))
        XCTAssertEqual(v("Apt/Unit"), .item(.street2))
        XCTAssertEqual(v("City, State, ZIP"), .excluded)
        XCTAssertEqual(v("City"), .item(.city))
        XCTAssertEqual(v("ZIP Code"), .item(.zip))
    }
}
