import ImageIO
import PDFKit
import UniformTypeIdentifiers
import XCTest
@testable import Stitch

/// A very thin image (a 600 × 1 px divider at 300 DPI) got a page 0 pt tall, which PDF readers drop or refuse.
final class ThinImageTests: XCTestCase {
    func testAThinImageStillGetsAPageAtLeastOnePointTall() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let url = fx.url("Line.png")
        let ctx = CGContext(data: nil, width: 600, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 1))
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImagePropertyDPIWidth: 300, kCGImagePropertyDPIHeight: 300] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let out = fx.url("Line.pdf")
        try ImageConverter.writePDF(images: [url], to: out)
        let box = try XCTUnwrap(PDFDocument(url: out)?.page(at: 0)?.bounds(for: .mediaBox))
        XCTAssertGreaterThanOrEqual(box.height, 1)
        XCTAssertEqual(box.width, 144, accuracy: 1)
    }
}
