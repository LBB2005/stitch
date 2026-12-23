import XCTest
@testable import Stitch

/// A form field placed far off the page (/Rect [1e20 …]) crashed To-Do and My Info: their ids turned the
/// position into an Int, which traps for a value that big (in Release too).
final class OffPageFieldTests: XCTestCase {
    func testATodoFarOffThePageHasAnId() {
        for x in [CGFloat(1e20), -1e20, .infinity, .nan] {
            let item = TodoItem(kind: .field, page: 0, rect: CGRect(x: x, y: 100, width: 0, height: 30), label: "First Name",
                                done: false, fieldName: "First Name")
            XCTAssertFalse(item.id.isEmpty)
        }
        let a = TodoItem(kind: .signature, page: 0, rect: CGRect(x: 1e20, y: 0, width: 10, height: 10), label: "Sign", done: false)
        let b = TodoItem(kind: .signature, page: 0, rect: CGRect(x: -1e20, y: 0, width: 10, height: 10), label: "Sign", done: false)
        XCTAssertNotEqual(a.id, b.id, "two such spots are still told apart")
    }

    func testAFieldMatchFarOffThePageHasAnId() {
        let field = AutoFill.Field(name: "First Name", toolTip: nil, value: "", page: 0,
                                   rect: CGRect(x: 1e20, y: 100, width: 0, height: 30))
        let match = AutoFill.FieldMatch(field: field, item: .firstName, value: "Jo", alreadyFilled: false)
        XCTAssertFalse(match.id.isEmpty)
    }

    func testOrdinaryIdsAreUnchanged() {
        let item = TodoItem(kind: .date, page: 2, rect: CGRect(x: 72.4, y: 100.6, width: 40, height: 12), label: "Date",
                            done: false)
        XCTAssertEqual(item.id, "date-2-72-101-")
    }
}
