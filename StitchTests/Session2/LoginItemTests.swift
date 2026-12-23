import ServiceManagement
import XCTest
@testable import Stitch

/// L22: "Open at login" waiting for approval in System Settings showed On, then Off the next time, with no
/// hint; and every failure said "install in Applications first", even from /Applications.
@MainActor
final class LoginItemTests: XCTestCase {
    func testWaitingForApprovalStaysOnWithANote() {
        XCTAssertEqual(LoginItem.state(for: .requiresApproval), .needsApproval)
        XCTAssertNotNil(LoginItem.note(for: .needsApproval))
        XCTAssertEqual(LoginItem.state(for: .enabled), .on)
        XCTAssertNil(LoginItem.note(for: .on))
        XCTAssertEqual(LoginItem.state(for: .notRegistered), .off)
        XCTAssertEqual(LoginItem.state(for: .notFound), .off)
    }

    func testTheFailureSaysWhatWentWrong() {
        let error = NSError(domain: "SMAppServiceErrorDomain", code: 1, userInfo: [NSLocalizedDescriptionKey: "Operation not permitted"])
        XCTAssertEqual(LoginItem.failureMessage(error, appURL: URL(fileURLWithPath: "/Applications/Stitch.app")),
                       "Couldn't change it: Operation not permitted")
        XCTAssertEqual(LoginItem.failureMessage(error, appURL: URL(fileURLWithPath: "/Users/me/Downloads/Stitch.app")),
                       "Couldn't change it: install Stitch in Applications first")
    }
}
