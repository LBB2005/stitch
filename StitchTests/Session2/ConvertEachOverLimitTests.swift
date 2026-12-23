import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Stitch

/// Convert to PDF with one PDF per image dropped each file's Shrink result: a file still over the upload limit
/// was saved with plain success, no warning and no Split, and a file that was shrunk wasn't reported either.
final class ConvertEachOverLimitTests: XCTestCase {
    private func png(_ fx: Fixtures, _ name: String, size: Int, seed: UInt32, dpi: Int = 72) throws -> URL {
        let url = fx.url(name)
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, fx.noise(width: size, height: size, seed: seed),
                                   [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func convert(_ urls: [URL], target: Int64, fx: Fixtures) throws -> JobResult {
        let files = urls.compactMap(InputFile.load)
        XCTAssertEqual(files.count, urls.count)
        let options = JobOptions(ocr: false, shrink: true, targetBytes: target, stripLocation: false, folder: fx.dir,
                                 baseName: "Converted")
        return try Pipeline.convertToPDF(files, combine: false, options: options, workDir: fx.dir) { _ in }
    }

    func testAFileStillOverTheLimitIsReportedAndCanBeSplit() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let small = try png(fx, "Small.png", size: 40, seed: 1)
        let big = try png(fx, "Big.png", size: 1600, seed: 2)
        let result = try convert([small, big], target: 200_000, fx: fx)
        let over = try XCTUnwrap(result.overLimit, "Big.pdf is still over 200 KB")
        XCTAssertEqual(over.saved?.lastPathComponent, "Big.pdf")
        XCTAssertEqual(over.baseName, "Big")
        XCTAssertTrue(FileManager.default.fileExists(atPath: over.best.path))
        let split = try Pipeline.split(over) { _ in }
        XCTAssertEqual(split.outputs.first?.lastPathComponent.hasPrefix("Big – Part 1 of"), true)
    }

    func testSeveralFilesOverTheLimitAreNamed() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let a = try png(fx, "One.png", size: 1600, seed: 3)
        let b = try png(fx, "Two.png", size: 1600, seed: 4)
        let result = try convert([a, b], target: 200_000, fx: fx)
        XCTAssertNil(result.overLimit, "Split takes one file")
        XCTAssertEqual(result.note, "Still over 200 KB: One.pdf, Two.pdf")
    }

    func testAShrunkFileIsReported() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let small = try png(fx, "Small.png", size: 40, seed: 5)
        // 600 DPI, so Shrink's steps really resample it.
        let big = try png(fx, "Big.png", size: 1600, seed: 6, dpi: 600)
        let bigPDF = fx.url("probe.pdf")
        try ImageConverter.writePDF(images: [big], to: bigPDF)
        // A limit the big one gets under once its image is stored as JPEG.
        let result = try convert([small, big], target: PDFTools.size(bigPDF) * 2 / 3, fx: fx)
        XCTAssertNil(result.overLimit)
        XCTAssertNotNil(result.shrink, "Big.pdf was shrunk to fit")
    }
}
