import XCTest
@testable import Stitch

/// M10: Fill My Info reads a field's name first and its tooltip second. `AutoFill.match` returns nil both
/// for "no match" and for "this field is about someone else", so a field named `Guardian_Phone[0]` with the
/// tooltip "Phone number" fell through to the tooltip and got your phone number. These run `AutoFill.plan`,
/// the call Fill My Info (`DocumentWindowController`) makes on the document's text fields.
final class BugScanM10Tests: XCTestCase {
    private func profile() -> Profile {
        var profile = Profile(firstName: "Alex", lastName: "Kim")
        profile.emails = [Profile.Email(address: "alex@example.com")]
        profile.phone = "555-0100"
        return profile
    }

    private func field(_ name: String, tip: String?) -> AutoFill.Field {
        AutoFill.Field(name: name, toolTip: tip, value: "", page: 0, rect: .zero)
    }

    /// The write-up's case, and the other someone-else fields it names.
    func testSomeoneElsesFieldIsNotFilledFromItsTooltip() {
        let fields = [
            field("Guardian_Phone[0]", tip: "Phone number"),
            field("EmergencyContact[0]", tip: "Phone"),
            field("Parent_Email[0]", tip: "Email address"),
            field("SpouseName[0]", tip: "Full name"),
        ]
        let plan = AutoFill.plan(fields: fields, profile: profile(), address: nil)
        XCTAssertEqual(plan.map(\.field.name), [], "filled someone else's field: \(plan.map { "\($0.field.name) = \($0.value)" })")
    }

    /// A name that rules the field out for another reason (a school's name, not yours) keeps the tooltip out too.
    func testExcludedNameIsNotFilledFromItsTooltip() {
        let plan = AutoFill.plan(fields: [field("SchoolName[0]", tip: "Name")], profile: profile(), address: nil)
        XCTAssertEqual(plan.map(\.value), [])
    }

    /// The tooltip is still used when the name says nothing either way.
    func testTooltipStillFillsAFieldWithAMeaninglessName() {
        let plan = AutoFill.plan(fields: [field("Text7[0]", tip: "Phone number")], profile: profile(), address: nil)
        XCTAssertEqual(plan.map(\.value), ["555-0100"])
    }

    /// A tooltip that says the field is someone else's still keeps it empty.
    func testSomeoneElsesTooltipStillKeepsItEmpty() {
        let plan = AutoFill.plan(fields: [field("Text8[0]", tip: "Emergency contact phone")], profile: profile(), address: nil)
        XCTAssertEqual(plan.map(\.value), [])
    }
}
