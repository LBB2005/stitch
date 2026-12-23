import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Stitch

/// A Convert job that failed on one file (not cancelled) stopped with an error and left the files it had
/// already saved, unreported. A file that can't be converted is now left out and named, and the rest convert.
final class ConvertFailureTests: XCTestCase {
    private func files(_ fx: Fixtures) throws -> [InputFile] {
        let good = fx.image("Good.png", type: .png)
        let bad = fx.image("Bad.png", type: .png)
        let list = [good, bad].compactMap(InputFile.load)
        XCTAssertEqual(list.count, 2)
        // Damaged after it was added (a sync client replacing it, a half-written download).
        try Data("not an image".utf8).write(to: bad)
        return list
    }

    private func options(_ fx: Fixtures) -> JobOptions {
        JobOptions(ocr: false, shrink: false, targetBytes: 30_000_000, stripLocation: false, folder: fx.dir, baseName: "Converted")
    }

    func testConvertToJPEGLeavesOutAFileItCantRead() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let result = try Pipeline.convertToJPEG(try files(fx), options: options(fx)) { _ in }
        XCTAssertEqual(result.outputs.map(\.lastPathComponent), ["Good.jpg"])
        XCTAssertEqual(result.skipped, ["Bad.png (couldn't be read)"])
    }

    func testConvertToPDFOnePerImageLeavesOutAFileItCantRead() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let result = try Pipeline.convertToPDF(try files(fx), combine: false, options: options(fx), workDir: fx.dir) { _ in }
        XCTAssertEqual(result.outputs.map(\.lastPathComponent), ["Good.pdf"])
        XCTAssertEqual(result.skipped, ["Bad.png (couldn't be read)"])
    }

    func testWhenNothingConvertsItFailsAndLeavesNoFolder() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let list = try files(fx)
        try Data("not an image".utf8).write(to: list[0].url)
        XCTAssertThrowsError(try Pipeline.convertToJPEG(list, options: options(fx)) { _ in })
        XCTAssertFalse(FileManager.default.fileExists(atPath: fx.dir.appendingPathComponent("Converted").path))
    }
}
