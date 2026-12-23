import XCTest
@testable import Stitch

/// Found by using the app: two recent files called "Lease.pdf" (in different folders) showed as two identical
/// "Lease" cards on the start window.
final class RecentNamesTests: XCTestCase {
    func testSameNamesGetTheirFolder() {
        let urls = [URL(fileURLWithPath: "/Users/me/Taxes/Lease.pdf"),
                    URL(fileURLWithPath: "/Users/me/Downloads/lease.pdf"),
                    URL(fileURLWithPath: "/Users/me/Downloads/Report.pdf")]
        XCTAssertEqual(RecentTile.names(for: urls), ["Lease · Taxes", "lease · Downloads", "Report"])
    }

    func testDifferentNamesStayShort() {
        XCTAssertEqual(RecentTile.names(for: [URL(fileURLWithPath: "/a/One.pdf"), URL(fileURLWithPath: "/b/Two.pdf")]),
                       ["One", "Two"])
    }
}
