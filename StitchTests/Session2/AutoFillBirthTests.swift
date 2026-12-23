import XCTest
@testable import Stitch

/// L13: any field with "birth" in its name got your date of birth, including Place of Birth and Birth Name.
final class AutoFillBirthTests: XCTestCase {
    func testDateOfBirthFieldsStillMatch() {
        for name in ["Date of Birth", "DOB", "Birthdate", "birth_date", "Birthday", "Applicant DOB"] {
            XCTAssertEqual(AutoFill.match(name), .dateOfBirth, name)
        }
    }

    func testOtherBirthFieldsAreLeftAlone() {
        for name in ["Place of Birth", "City of Birth", "Country of birth", "Birth Name", "birthplace",
                     "State of Birth", "Town of birth", "Birth Certificate Number", "Surname at birth"] {
            XCTAssertNotEqual(AutoFill.match(name), .dateOfBirth, name)
            XCTAssertNotEqual(AutoFill.match(name), .city, name)
            XCTAssertNotEqual(AutoFill.match(name), .country, name)
            XCTAssertNotEqual(AutoFill.match(name), .state, name)
        }
    }
}
