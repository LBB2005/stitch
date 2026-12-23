import XCTest
@testable import Stitch

/// A rebuild whose changed pages are all deleted from the plan swaps nothing in: its working copy was left
/// untracked, on disk until the tab closed.
final class ShownCopiesUnusedTests: XCTestCase {
    func testACopyNoPageComesFromIsHandedBackAtOnce() {
        let base = URL(fileURLWithPath: "/tmp/working-0.pdf")
        let unused = URL(fileURLWithPath: "/tmp/working-1.pdf")
        var copies = ShownCopies(base: base)
        XCTAssertEqual(copies.show(unused, pages: []), [unused])
        XCTAssertEqual(copies.inUse, [base])
    }
}
