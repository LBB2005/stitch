import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// HEIC/PNG/… → JPEG, and images → PDF pages. Reads the source, writes a new file.
enum ImageConverter {
    enum Failure: LocalizedError {
        case unreadable(String)
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .unreadable(let name): "Couldn't read \(name)."
            case .writeFailed(let name): "Couldn't write \(name)."
            }
        }
    }

    /// A photo's page is scaled down so its long side is at most A4's (842 pt); the image keeps every pixel.
    static let maxPageSide: CGFloat = 842

    struct Loaded {
        /// Upright: the EXIF orientation has been applied to the pixels.
        let image: CGImage
        let properties: [CFString: Any]
        /// The file's EXIF orientation (1 = already upright).
        let orientation: Int
    }

    /// How many pages the image file holds: every page of a TIFF (scanners write one file per document);
    /// one for anything else, so an animated GIF or a HEIC burst makes one page, not one per frame.
    static func pageCount(_ url: URL) -> Int {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }), type.conforms(to: .tiff) else { return 1 }
        return max(1, CGImageSourceGetCount(source))
    }

    static func load(_ url: URL, page: Int = 0) throws -> Loaded {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > page else {
            throw Failure.unreadable(url.lastPathComponent)
        }
        let props = CGImageSourceCopyPropertiesAtIndex(source, page, nil) as? [CFString: Any] ?? [:]
        let width = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        // Unequal DPI (faxes: 204 × 98): ImageIO's thumbnail squeezes the image to square pixels, losing a
        // quarter of them. Upright ones are read as stored; `pageSize` gives the page its true shape.
        let (dpiX, dpiY) = dpi(props)
        if dpiX > 0, dpiY > 0, dpiX != dpiY, orientation == 1,
           let full = CGImageSourceCreateImageAtIndex(source, page, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) {
            return Loaded(image: full, properties: props, orientation: orientation)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height, 1),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, page, options as CFDictionary) else {
            throw Failure.unreadable(url.lastPathComponent)
        }
        return Loaded(image: image, properties: props, orientation: orientation)
    }

    // MARK: JPEG

    /// Writes an upright JPEG. Keeps the camera metadata except location (when `stripLocation`).
    static func writeJPEG(from src: URL, page: Int = 0, to dst: URL, quality: Double = 0.9, stripLocation: Bool) throws {
        let loaded = try load(src, page: page)
        var meta = loaded.properties
        meta[kCGImagePropertyOrientation] = 1
        if var tiff = meta[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            meta[kCGImagePropertyTIFFDictionary] = tiff
        }
        if stripLocation {
            meta.removeValue(forKey: kCGImagePropertyGPSDictionary)
            // IPTC carries location as text too (city, area, country).
            if var iptc = meta[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
                for key in [kCGImagePropertyIPTCCity, kCGImagePropertyIPTCSubLocation, kCGImagePropertyIPTCProvinceState,
                            kCGImagePropertyIPTCCountryPrimaryLocationName, kCGImagePropertyIPTCCountryPrimaryLocationCode] {
                    iptc.removeValue(forKey: key)
                }
                meta[kCGImagePropertyIPTCDictionary] = iptc
            }
        }
        for key in [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyHasAlpha,
                    kCGImagePropertyDepth, kCGImagePropertyPNGDictionary] {
            meta.removeValue(forKey: key)
        }
        meta[kCGImageDestinationLossyCompressionQuality] = quality

        guard let image = opaque(loaded.image),
              let dest = CGImageDestinationCreateWithURL(dst as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Failure.writeFailed(dst.lastPathComponent)
        }
        CGImageDestinationAddImage(dest, image, meta as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: dst)
            throw Failure.writeFailed(dst.lastPathComponent)
        }
    }

    /// JPEG has no transparency: transparent areas become white instead of black.
    private static func opaque(_ image: CGImage) -> CGImage? {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return image
        default: break
        }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(rect)
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }

    // MARK: PDF

    /// One page per image (every page of a TIFF), each page the image's shape.
    static func writePDF(images: [URL], to dst: URL) throws {
        var box = CGRect.zero
        let info = [kCGPDFContextCreator: "Stitch"] as CFDictionary
        guard let ctx = CGContext(dst as CFURL, mediaBox: &box, info) else {
            throw Failure.writeFailed(dst.lastPathComponent)
        }
        for url in images {
            for n in 0..<pageCount(url) {
                try Task.checkCancellation()
                let loaded = try load(url, page: n)
                let size = pageSize(for: loaded)
                var page = CGRect(origin: .zero, size: size)
                let pageInfo = [kCGPDFContextMediaBox: NSData(bytes: &page, length: MemoryLayout<CGRect>.size)] as CFDictionary
                ctx.beginPDFPage(pageInfo)
                ctx.interpolationQuality = .high
                ctx.draw(embeddable(loaded, source: url), in: page)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
    }

    /// The page size in points: the image's size at its own DPI (each direction's own, for faxes), upright,
    /// scaled down to fit `maxPageSide`.
    static func pageSize(for loaded: Loaded) -> CGSize {
        let (dpiX, dpiY) = dpi(loaded.properties)
        let x = dpiX > 0 ? dpiX : dpiY > 0 ? dpiY : 72
        let y = dpiY > 0 ? dpiY : x
        var size: CGSize
        if let w = loaded.properties[kCGImagePropertyPixelWidth] as? Int, let h = loaded.properties[kCGImagePropertyPixelHeight] as? Int,
           w > 0, h > 0 {
            size = CGSize(width: CGFloat(w) * 72 / x, height: CGFloat(h) * 72 / y)
            if (5...8).contains(loaded.orientation) { size = CGSize(width: size.height, height: size.width) }
        } else {
            size = CGSize(width: CGFloat(loaded.image.width) * 72 / x, height: CGFloat(loaded.image.height) * 72 / x)
        }
        let long = max(size.width, size.height)
        if long > maxPageSide {
            let scale = maxPageSide / long
            size = CGSize(width: size.width * scale, height: size.height * scale)
        }
        // At least 1 pt each way: a zero-size page (a 1-px line at 300 DPI) is no page at all to a PDF reader.
        return CGSize(width: max(1, size.width.rounded()), height: max(1, size.height.rounded()))
    }

    /// The JPEG's own compressed data without its metadata (EXIF, GPS, IPTC, XMP), losslessly: the photo's bytes
    /// go into the PDF as they are, and its location mustn't go with them. The colour profile stays.
    private static func withoutMetadata(_ url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageDestinationMetadata: CGImageMetadataCreateMutable(),
                                        kCGImageMetadataShouldExcludeGPS: true, kCGImageMetadataShouldExcludeXMP: true]
        guard CGImageDestinationCopyImageSource(dest, source, options as CFDictionary, nil) else { return nil }
        return out as Data
    }

    /// The stored horizontal and vertical DPI (0 when missing).
    private static func dpi(_ props: [CFString: Any]) -> (Double, Double) {
        func value(_ key: CFString) -> Double { (props[key] as? NSNumber)?.doubleValue ?? 0 }
        return (max(0, value(kCGImagePropertyDPIWidth)), max(0, value(kCGImagePropertyDPIHeight)))
    }

    /// Photos go into the PDF as JPEG data (an upright JPEG file is passed through untouched), so a
    /// 3 MB HEIC makes a ~3 MB page rather than 36 MB of raw pixels. Images with transparency stay lossless.
    private static func embeddable(_ loaded: Loaded, source: URL) -> CGImage {
        switch loaded.image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: break
        default: return loaded.image
        }
        let isJPEG = UTType(filenameExtension: source.pathExtension)?.conforms(to: .jpeg) ?? false
        if isJPEG, loaded.orientation == 1, let bytes = withoutMetadata(source),
           let provider = CGDataProvider(data: bytes as CFData),
           let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
            return image
        }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return loaded.image
        }
        CGImageDestinationAddImage(dest, loaded.image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(dest), let provider = CGDataProvider(data: data),
              let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            return loaded.image
        }
        return image
    }
}
