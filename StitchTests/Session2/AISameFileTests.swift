import XCTest
@testable import Stitch

/// Ask AI matches the other PDF's tab however its path is written: through a symlinked folder to a file that's
/// there, or to one renamed away since (matched by where it was).
final class AISameFileTests: XCTestCase {
    func testAFileThroughASymlinkedFolder() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("AISameFile-\(UUID().uuidString)")
        let real = root.appendingPathComponent("real")
        try fm.createDirectory(at: real, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let link = root.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: real)
        let file = real.appendingPathComponent("Lease v2.pdf")
        try Data("%PDF-1.4".utf8).write(to: file)
        XCTAssertTrue(AIState.sameFile(link.appendingPathComponent("Lease v2.pdf"), file))
        XCTAssertTrue(AIState.sameFile(link.appendingPathComponent("Gone.pdf"), real.appendingPathComponent("Gone.pdf")),
                      "a file renamed away matches by its folder")
        XCTAssertFalse(AIState.sameFile(link.appendingPathComponent("Other.pdf"), file))
    }
}
