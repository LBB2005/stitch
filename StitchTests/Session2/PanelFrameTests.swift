import XCTest
@testable import Stitch

/// L20: the panel's height limit came from the screen the panel was last on, while its top came from the
/// icon's screen, so with two displays of different heights it ran off the bottom or stopped short.
@MainActor
final class PanelFrameTests: XCTestCase {
    func testTheLimitIsTheIconsScreen() {
        // The icon's screen: a short display above the main one, usable from y = 1080 to 1800.
        let f = PanelController.frame(midX: 500, top: 1794, floor: 1080, contentHeight: 900)
        XCTAssertGreaterThanOrEqual(f.minY, 1080, "never below the icon's screen")
        XCTAssertEqual(f.maxY, 1794)
        XCTAssertEqual(f.height, 1794 - 1080 - 12)
    }

    func testShortContentKeepsItsHeight() {
        let f = PanelController.frame(midX: 500, top: 1794, floor: 1080, contentHeight: 300)
        XCTAssertEqual(f.height, 300)
    }
}
