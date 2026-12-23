import PDFKit
import XCTest
@testable import Stitch

/// The original moved in Finder while its tab was open: Save Copy As onto it at its new place (Replace
/// confirmed) overwrote it, because the guard compared against the path the tab had opened.
@MainActor
final class SaveOverMovedOriginalTests: XCTestCase {
    func testSaveCopyAsRefusesTheOriginalAtItsNewPlace() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let original = try fx.textPDF("Lease.pdf", pages: 2, label: "Lease")
        let session = try EditSession(original: original, password: nil)
        defer { session.close() }
        let moved = fx.dir.appendingPathComponent("Moved", isDirectory: true)
        try FileManager.default.createDirectory(at: moved, withIntermediateDirectories: true)
        let newPlace = moved.appendingPathComponent("Lease.pdf")
        try FileManager.default.moveItem(at: original, to: newPlace)
        let before = try Data(contentsOf: newPlace)

        let block = try XCTUnwrap(session.blocks(onPage: 0).first)
        session.commitText("Edited", for: block, editing: nil)
        let request = session.saveRequest(fallbackFolder: fx.dir, exactDestination: newPlace)
        XCTAssertThrowsError(try SaveCopy.run(request)) { error in
            guard case SaveCopy.Failure.wouldReplaceOriginal = error else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(try Data(contentsOf: newPlace), before, "the original is untouched")
    }

    func testAnotherTabsMovedOriginalIsProtectedToo() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let mine = try fx.textPDF("Mine.pdf", pages: 1, label: "Mine")
        let theirs = try fx.textPDF("Theirs.pdf", pages: 1, label: "Theirs")
        let session = try EditSession(original: mine, password: nil)
        let other = try EditSession(original: theirs, password: nil)
        defer { session.close(); other.close() }
        let newPlace = fx.dir.appendingPathComponent("Theirs moved.pdf")
        try FileManager.default.moveItem(at: theirs, to: newPlace)
        let before = try Data(contentsOf: newPlace)
        let request = session.saveRequest(fallbackFolder: fx.dir, exactDestination: newPlace, protected: [other.original],
                                          protectedIDs: [other.originalID].compactMap { $0 })
        XCTAssertThrowsError(try SaveCopy.run(request))
        XCTAssertEqual(try Data(contentsOf: newPlace), before)
    }
}
