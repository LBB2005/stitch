import ImageIO
import PDFKit
import UniformTypeIdentifiers
import XCTest
@testable import Stitch

/// An upright JPEG goes into a PDF as its own bytes, and those carried the photo's location (GPS, and the IPTC
/// city) into every PDF made from it: Convert to PDF, Merge, Combine.
final class PDFPhotoLocationTests: XCTestCase {
    func testAPhotosLocationIsLeftOutOfThePDF() throws {
        let fx = try Fixtures()
        defer { fx.cleanUp() }
        let jpg = fx.url("Photo.jpg")
        let ctx = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(jpg as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, ctx.makeImage()!, [
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 40.7484, kCGImagePropertyGPSLatitudeRef: "N"],
            kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCity: "Gotham Heights"]] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let pdf = fx.url("Photo.pdf")
        try ImageConverter.writePDF(images: [jpg], to: pdf)
        let data = try Data(contentsOf: pdf)
        XCTAssertNil(data.range(of: Data("Gotham Heights".utf8)), "the city is gone")
        let start = try XCTUnwrap(data.range(of: Data([0xFF, 0xD8, 0xFF])), "the photo is still stored as JPEG")
        let source = try XCTUnwrap(CGImageSourceCreateWithData(Data(data[start.lowerBound...]) as CFData, nil))
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        XCTAssertNil(props[kCGImagePropertyGPSDictionary], "no GPS in the PDF's copy of the photo")
        XCTAssertEqual(CGImageSourceCreateImageAtIndex(source, 0, nil)?.colorSpace?.name, CGColorSpace.displayP3,
                       "its colour profile stays")
        XCTAssertLessThan(data.count, 20_000, "passed through, not redrawn as raw pixels")
    }
}
