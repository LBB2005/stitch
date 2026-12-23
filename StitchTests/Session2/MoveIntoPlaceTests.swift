import ImageIO
import XCTest
@testable import Stitch

/// L18: JPEG output was written straight to the name `uniqueURL` chose, and ImageIO replaces a file that's there.
/// Two jobs at once (the menu bar and Combine) choosing the same name could overwrite one output. Every output
/// is now written aside and moved into place; the move never replaces a file.
final class MoveIntoPlaceTests: XCTestCase {
    var fx: Fixtures!
    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = fx.url(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func testAFreeNameIsUsed() throws {
        let temp = try file("work.jpg", "new")
        let dest = try OutputNaming.moveIntoPlace(temp, in: fx.dir, base: "Photo", ext: "jpg")
        XCTAssertEqual(dest.lastPathComponent, "Photo.jpg")
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
    }

    /// The name looked free when it was chosen, but another job wrote there first.
    func testANameTakenInTheMeantimeIsSkippedNotReplaced() throws {
        let theirs = try file("Photo.jpg", "another job's output")
        let temp = try file("work.jpg", "new")
        let dest = try OutputNaming.moveIntoPlace(temp, in: fx.dir, base: "Photo", ext: "jpg", taken: { _ in false })
        XCTAssertEqual(dest.lastPathComponent, "Photo (2).jpg")
        XCTAssertEqual(try String(contentsOf: theirs, encoding: .utf8), "another job's output")
        XCTAssertEqual(try String(contentsOf: dest, encoding: .utf8), "new")
    }

    func testConvertingToJPEGNeverReplacesAFile() throws {
        let png = fx.url("Photo.png")
        let image = fx.textImage("Hi", width: 40, height: 20)
        let destination = CGImageDestinationCreateWithURL(png as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let existing = try file("Photo.jpg", "already here")
        let options = JobOptions(ocr: false, shrink: false, targetBytes: 0, stripLocation: true, folder: fx.dir, baseName: "Photo")
        let input = InputFile(url: png, kind: .image(jpeg: false), bytes: 100, pageCount: nil)
        let result = try Pipeline.convertToJPEG([input], options: options) { _ in }
        XCTAssertEqual(result.outputs.map(\.lastPathComponent), ["Photo (2).jpg"])
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "already here")
    }
}
