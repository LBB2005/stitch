import XCTest
@testable import Stitch

/// The LibreOffice profile folder was the same for every copy of Stitch, while the gate that keeps conversions
/// one at a time only spans one app: a Debug build and the installed app converting at once shared a profile.
final class OfficeProfileTests: XCTestCase {
    func testEachAppHasItsOwnLibreOfficeProfile() throws {
        let id = try XCTUnwrap(Bundle.main.bundleIdentifier)
        XCTAssertEqual(OfficeConverter.profileURL.deletingLastPathComponent().lastPathComponent, id)
        XCTAssertEqual(OfficeConverter.profileURL.lastPathComponent, "LibreOfficeProfile")
    }
}
