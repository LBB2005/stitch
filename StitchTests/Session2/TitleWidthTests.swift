import AppKit
import XCTest
@testable import Stitch

/// The toolbar gives the title its fitting width and pushes tools into the overflow menu when they don't fit,
/// so a long name (an Ask AI suggestion, say) must not ask for more than leaves room for every tool beside the
/// sidebar in a new document window (1180 points wide).
@MainActor
final class TitleWidthTests: XCTestCase {
    private func width(_ name: String) -> CGFloat {
        let title = TitleView()
        title.set(name: name, detail: "3 pages")
        title.layoutSubtreeIfNeeded()
        return title.fittingSize.width
    }

    func testALongNameLeavesRoomForTheTools() {
        XCTAssertLessThanOrEqual(width("Tenancy Agreement – $1,200 Monthly Rent – 2027 – signed copy.pdf"), 280)
    }

    func testAShortNameStillHugsItsText() {
        let short = width("Lease.pdf")
        XCTAssertLessThan(short, 120)
        XCTAssertGreaterThanOrEqual(short, 90)
    }
}
