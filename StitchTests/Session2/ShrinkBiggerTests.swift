import CoreGraphics
import PDFKit
import XCTest
@testable import Stitch

/// A black-and-white scan (1 bit per pixel) gets bigger when Shrink redraws it as 8-bit JPEG. Shrink offered that
/// bigger copy as "the best": the Done screen said "Still 134.7 MB with images at 150 DPI" for a 9.9 MB file, and
/// Split cut the bloated copy into many low-quality parts. A file between 98% and 100% of the limit got the
/// warning too, though it fits.
final class ShrinkBiggerTests: XCTestCase {
    /// Pages of 1-bit "text": short black dashes in lines, at 300 DPI on Letter, different on every page (as a
    /// real scan is, so pages don't share one image).
    static func blackAndWhiteScan(_ url: URL, pages: Int) {
        let w = 2550, h = 3300, rowBytes = (w + 7) / 8
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        for page in 0..<pages {
            var bits = [UInt8](repeating: 0xFF, count: rowBytes * h)
            var seed = UInt32(7 + page * 7919)
            func next() -> UInt32 { seed = seed &* 1_664_525 &+ 1_013_904_223; return seed >> 8 }
            for line in stride(from: 300, to: h - 300, by: 60) {
                var x = 300
                while x < w - 300 {
                    let word = 40 + Int(next() % 120)
                    for y in line..<(line + 28) where next() % 5 != 0 {
                        for xx in x..<min(x + word, w - 300) where next() % 4 != 0 {
                            bits[y * rowBytes + xx / 8] &= ~(0x80 >> UInt8(xx % 8))
                        }
                    }
                    x += word + 30
                }
            }
            let provider = CGDataProvider(data: Data(bits) as CFData)!
            let image = CGImage(width: w, height: h, bitsPerComponent: 1, bitsPerPixel: 1, bytesPerRow: rowBytes,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
            ctx.beginPDFPage(nil)
            ctx.draw(image, in: box)
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }

    private func merge(_ src: URL, target: Int64, fx: Fixtures) async throws -> JobResult {
        let file = try XCTUnwrap(InputFile.load(src))
        let work = fx.dir.appendingPathComponent("work-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let (prepared, _) = try await Pipeline.prepare([file], workDir: work) { _ in }
        let pages = (0..<(file.pageCount ?? 1)).map { PageRef(fileID: file.id, index: $0) }
        let options = JobOptions(ocr: false, shrink: true, targetBytes: target, stripLocation: false, folder: fx.dir,
                                 baseName: "Out")
        return try Pipeline.merge(pages: pages, sources: prepared, options: options, workDir: work, skipped: []) { _ in }
    }

    func testShrinkStopsWhenItMakesTheFileBigger() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let src = fx.url("Scan.pdf")
        Self.blackAndWhiteScan(src, pages: 2)
        var steps: [Int] = []
        let outcome = try PDFShrinker.fit(src, target: PDFTools.size(src) / 2, workDir: fx.dir) { steps.append($0.dpi) }
        XCTAssertEqual(steps, [300], "the first step came out bigger than the original: no point going on")
        guard case .tooBig(let best, _) = outcome else { return XCTFail("expected tooBig") }
        XCTAssertGreaterThan(PDFTools.size(best), PDFTools.size(src), "this scan really does grow when redrawn")
    }

    func testOverTheLimitOffersTheFullQualityFileWhenItsSmaller() async throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let src = fx.url("Scan.pdf")
        Self.blackAndWhiteScan(src, pages: 4)
        let size = PDFTools.size(src)
        let result = try await merge(src, target: size * 3 / 4, fx: fx)
        let over = try XCTUnwrap(result.overLimit)
        XCTAssertLessThanOrEqual(over.bestBytes, result.bytes, "never offers a copy bigger than the one saved")
        XCTAssertNil(over.dpi, "the offered copy is the full-quality one")
        XCTAssertEqual(over.best, result.outputs.first)
        let split = try Pipeline.split(over) { _ in }
        XCTAssertLessThan(split.bytes, size * 3 / 2, "the parts add up to about the original, not a bloated redraw")
        XCTAssertEqual(split.note, "Each part is under \(ByteSize.string(size * 3 / 4)), at full quality.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.outputs[0].path), "the saved file stays")
    }

    func testJustUnderTheLimitIsNotOverIt() async throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let src = fx.url("Scan.pdf")
        Self.blackAndWhiteScan(src, pages: 2)
        // Between 98% and 100% of the limit: Shrink tries (it aims for 98%), but the saved file fits.
        let result = try await merge(src, target: Int64(Double(PDFTools.size(src)) / 0.99), fx: fx)
        XCTAssertLessThanOrEqual(result.bytes, Int64(Double(PDFTools.size(src)) / 0.99))
        XCTAssertNil(result.overLimit)
    }
}
