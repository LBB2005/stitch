import ImageIO
import PDFKit
import UniformTypeIdentifiers
import XCTest
@testable import Stitch

/// A page's size used the image's horizontal DPI for both directions. Faxes are scanned at 204 × 98 DPI
/// ("standard") or 204 × 196 ("fine"); ImageIO squeezed such an image to square pixels within its stored
/// size, so a faxed letter came out at 77% size (470 × 610 pt) with a quarter of its pixels gone.
final class FaxDPITests: XCTestCase {
    func testAStandardFaxPageKeepsItsShape() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let url = fx.url("Fax.tiff")
        let ctx = CGContext(data: nil, width: 1728, height: 1078, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 1728, height: 1078))
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImagePropertyDPIWidth: 204, kCGImagePropertyDPIHeight: 98] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let out = fx.url("Fax.pdf")
        try ImageConverter.writePDF(images: [url], to: out)
        let box = try XCTUnwrap(PDFDocument(url: out)?.page(at: 0)?.bounds(for: .mediaBox))
        // 1728 / 204 = 8.47 in wide, 1078 / 98 = 11 in tall: a letter page (610 × 792 pt).
        XCTAssertEqual(box.width, 610, accuracy: 2)
        XCTAssertEqual(box.height, 792, accuracy: 2)
        let loaded = try ImageConverter.load(url)
        XCTAssertEqual([loaded.image.width, loaded.image.height], [1728, 1078], "every scanned pixel is kept")
    }
}
