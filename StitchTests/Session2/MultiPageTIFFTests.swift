import ImageIO
import PDFKit
import UniformTypeIdentifiers
import XCTest
@testable import Stitch

/// A scanner's multi-page TIFF became only its first page: in a merge, in Convert to PDF and in Convert to JPEG.
/// Every page of a TIFF is used now; an animated GIF still makes one page.
final class MultiPageTIFFTests: XCTestCase {
    var fx: Fixtures!
    override func setUpWithError() throws { fx = try Fixtures() }
    override func tearDown() { fx.cleanUp() }

    /// `frames` images of different widths, in one file of `type`.
    private func multiFrame(_ name: String, type: UTType, frames: Int) -> URL {
        let url = fx.url(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, frames, nil)!
        for n in 0..<frames {
            let ctx = CGContext(data: nil, width: 200 + 100 * n, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.1 * CGFloat(n + 1), alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 200 + 100 * n, height: 300))
            CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        }
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    func testEveryPageOfATIFFBecomesAPage() throws {
        let scan = multiFrame("Scan.tiff", type: .tiff, frames: 3)
        let out = fx.url("Scan.pdf")
        try ImageConverter.writePDF(images: [scan], to: out)
        let doc = try XCTUnwrap(PDFDocument(url: out))
        XCTAssertEqual(doc.pageCount, 3)
        XCTAssertEqual(doc.page(at: 2)?.bounds(for: .mediaBox).width, 400, "each page keeps its own size")
    }

    func testAnAnimatedGIFStaysOnePage() throws {
        let gif = multiFrame("Wave.gif", type: .gif, frames: 3)
        let out = fx.url("Wave.pdf")
        try ImageConverter.writePDF(images: [gif], to: out)
        XCTAssertEqual(PDFDocument(url: out)?.pageCount, 1)
        XCTAssertEqual(InputFile.load(gif)?.pageCount, 1)
    }

    func testTheFileListCountsATIFFsPages() throws {
        XCTAssertEqual(InputFile.load(multiFrame("Scan.tif", type: .tiff, frames: 4))?.pageCount, 4)
    }

    func testConvertingATIFFToJPEGWritesEveryPage() throws {
        let scan = try XCTUnwrap(InputFile.load(multiFrame("Scan.tiff", type: .tiff, frames: 3)))
        let options = JobOptions(ocr: false, shrink: false, targetBytes: 30_000_000, stripLocation: true,
                                 folder: fx.dir, baseName: "Scan")
        let result = try Pipeline.convertToJPEG([scan], options: options) { _ in }
        XCTAssertEqual(result.outputs.count, 3)
        XCTAssertEqual(Set(result.outputs.map(\.lastPathComponent)), ["Scan page 1.jpg", "Scan page 2.jpg", "Scan page 3.jpg"])
        XCTAssertTrue(result.outputs.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }
}
