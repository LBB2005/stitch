import XCTest
@testable import Stitch

/// A form with one "Address" box and no City, State or ZIP boxes got only your street from Fill My Info.
final class AutoFillOneAddressBoxTests: XCTestCase {
    private var profile: Profile {
        var p = Profile()
        p.firstName = "Ada"
        p.lastName = "Lovelace"
        p.addresses = [Profile.Address(street: "12 Analytical Way", city: "Springfield", state: "IL", zip: "62704")]
        return p
    }

    private func field(_ name: String, _ n: Int) -> AutoFill.Field {
        AutoFill.Field(name: name, toolTip: nil, value: "", page: 0, rect: CGRect(x: 72, y: 700 - CGFloat(n) * 30, width: 200, height: 20))
    }

    func testALoneAddressBoxGetsTheWholeAddress() {
        let plan = AutoFill.plan(fields: [field("Name", 0), field("Address", 1)], profile: profile, address: nil)
        XCTAssertEqual(plan.first { $0.field.name == "Address" }?.value, "12 Analytical Way, Springfield, IL 62704")
    }

    func testWithCityAndZipBoxesTheAddressBoxIsTheStreet() {
        let fields = [field("Address", 0), field("City", 1), field("State", 2), field("ZIP", 3)]
        let plan = AutoFill.plan(fields: fields, profile: profile, address: nil)
        XCTAssertEqual(plan.first { $0.field.name == "Address" }?.value, "12 Analytical Way")
        XCTAssertEqual(plan.first { $0.field.name == "City" }?.value, "Springfield")
    }
}
