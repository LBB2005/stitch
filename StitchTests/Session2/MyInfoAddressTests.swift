import XCTest
@testable import Stitch

/// L10: My Info's pills kept a chosen address in range but Fill My Info didn't: after the chosen address was
/// deleted, the pills showed one address and Fill used another. A blank first address also stood in for
/// "the first address", so nothing from the real one was offered.
final class MyInfoAddressTests: XCTestCase {
    private func address(_ label: String, _ street: String) -> Profile.Address {
        var a = Profile.Address()
        a.label = label
        a.street = street
        return a
    }

    func testAChosenAddressPastTheEndIsTheLastOne() {
        var p = Profile()
        p.addresses = [address("Home", "1 Main St"), address("Work", "2 Office Rd")]
        XCTAssertEqual(p.filledAddress(at: 5)?.street, "2 Office Rd", "the same one the panel's picker shows")
        XCTAssertEqual(p.filledAddress(at: 0)?.street, "1 Main St")
        XCTAssertNil(p.filledAddress(at: nil))
        XCTAssertNil(Profile().filledAddress(at: 0))
    }

    func testABlankAddressIsSkipped() {
        var p = Profile()
        p.addresses = [Profile.Address(), address("Work", "2 Office Rd")]
        XCTAssertEqual(p.value(.street), "2 Office Rd")
        XCTAssertEqual(p.filledAddress(at: 0)?.street, "2 Office Rd")
    }
}
