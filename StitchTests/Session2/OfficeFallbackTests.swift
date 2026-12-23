import XCTest
@testable import Stitch

/// L15: when the Excel fit-to-width step timed out, its error went straight out of `convert`, so the plain
/// conversion the comment promises never ran (after a 3-minute wait).
final class OfficeFallbackTests: XCTestCase {
    func testATimedOutFitStepFallsBack() async throws {
        let fitted = try await OfficeConverter.attemptFit { throw OfficeConverter.Failure.timedOut("Budget.xlsx") }
        XCTAssertFalse(fitted)
    }

    func testAFitStepThatFailsToStartFallsBack() async throws {
        let fitted = try await OfficeConverter.attemptFit { throw CocoaError(.executableNotLoadable) }
        XCTAssertFalse(fitted)
    }

    func testCancelStillStopsTheConversion() async {
        do {
            _ = try await OfficeConverter.attemptFit { throw CancellationError() }
            XCTFail("Cancel must not fall back")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }

    func testAFinishedFitStepPassesItsResultOn() async throws {
        let ok = try await OfficeConverter.attemptFit { true }
        let failed = try await OfficeConverter.attemptFit { false }
        XCTAssertTrue(ok)
        XCTAssertFalse(failed)
    }
}
