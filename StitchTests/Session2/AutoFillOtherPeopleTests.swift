import XCTest
@testable import Stitch

/// Fill My Info put your name into fields that ask for someone else's ("Child's Name" on a permission slip,
/// "Attorney Email", "Notary Name"), and read "Applicant_fName" as your full name.
final class AutoFillOtherPeopleTests: XCTestCase {
    func testFieldsForSomeoneElseAreLeftEmpty() {
        for name in ["Child's Name", "Child First Name", "Dependent Name", "Daughter Last Name", "Sibling Name",
                     "Attorney Email", "Lawyer Phone", "Notary Name", "Dentist Phone", "Veterinarian Name"] {
            XCTAssertEqual(AutoFill.verdict(name), .excluded, name)
        }
    }

    func testYourOwnFieldsStillFill() {
        XCTAssertEqual(AutoFill.verdict("Personal Email"), .item(.email))
        XCTAssertEqual(AutoFill.verdict("Person Name"), .item(.fullName))
        XCTAssertEqual(AutoFill.verdict("Reason Phone"), .item(.phone))
    }

    func testAShortFormAfterAPrefixIsStillAFirstOrLastName() {
        XCTAssertEqual(AutoFill.verdict("Applicant_fName"), .item(.firstName))
        XCTAssertEqual(AutoFill.verdict("applicant_lName[0]"), .item(.lastName))
    }
}
