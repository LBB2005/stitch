import CoreGraphics
import Foundation
import PDFKit
import Quartz

/// Shrink to fit an upload limit, quality first: only embedded images are resampled and re-encoded
/// (text and vector content is redrawn exactly as it was), one step at a time, stopping at the first
/// step that fits. It never goes below 150 DPI or JPEG quality 0.75.
enum PDFShrinker {
    struct Step: Equatable, Sendable {
        let dpi: Int
        let quality: Double
    }

    static let ladder = [Step(dpi: 300, quality: 0.85), Step(dpi: 220, quality: 0.8), Step(dpi: 150, quality: 0.75)]

    enum Outcome: Sendable {
        /// Already under the target; nothing was written.
        case fits
        case shrunk(URL, Step)
        /// No step got under the target. `best` is the smallest version made, which can still be bigger than
        /// the source: redrawing a black-and-white scan as JPEG makes it grow.
        case tooBig(best: URL, Step)
    }

    /// Tries each step in turn. Results are written into `workDir`. A step that comes out no smaller than the
    /// source ends the ladder: lower steps re-encode the same way and won't help enough to be worth a redraw.
    static func fit(_ src: URL, target: Int64, workDir: URL, onStep: (Step) -> Void) throws -> Outcome {
        let original = PDFTools.size(src)
        guard original > target else { return .fits }
        var smallest: (url: URL, step: Step, bytes: Int64)?
        for step in ladder {
            try Task.checkCancellation()
            onStep(step)
            let out = workDir.appendingPathComponent("shrunk-\(step.dpi)-\(UUID().uuidString).pdf")
            try render(src, step: step, to: out)
            let bytes = PDFTools.size(out)
            if bytes <= target { return .shrunk(out, step) }
            if let s = smallest, s.bytes <= bytes {
                try? FileManager.default.removeItem(at: out)
            } else {
                if let s = smallest { try? FileManager.default.removeItem(at: s.url) }
                smallest = (out, step, bytes)
            }
            if bytes >= original { break }
        }
        return .tooBig(best: smallest!.url, smallest!.step)
    }

    /// Redraws every page through a Quartz filter that downsamples images above `step.dpi` and stores them
    /// as JPEG at `step.quality`. Other annotations (filled fields, comments, signatures) are flattened into
    /// the pages first, since the redraw only draws page content. Each page is drawn in its own unturned
    /// orientation and keeps its turn (/Rotate): the filter leaves images drawn under a turned transform at full
    /// resolution. Links are put back afterwards; bookmarks are added by the caller.
    static func render(_ src: URL, step: Step, to dst: URL) throws {
        let flattened = try PDFTools.flattenedCopy(of: src, workDir: dst.deletingLastPathComponent())
        defer { if let flattened { try? FileManager.default.removeItem(at: flattened) } }
        guard let doc = CGPDFDocument((flattened ?? src) as CFURL) else { throw PDFTools.Failure.unreadable(src.lastPathComponent) }
        var box = CGRect.zero
        guard let ctx = CGContext(dst as CFURL, mediaBox: &box, [kCGPDFContextCreator: "Stitch"] as CFDictionary),
              let filter = QuartzFilter(properties: filterProperties(step)), filter.apply(to: ctx) else {
            throw PDFTools.Failure.writeFailed
        }
        for i in 0..<doc.numberOfPages {
            try Task.checkCancellation()
            guard let page = doc.page(at: i + 1) else { continue }
            let crop = page.getBoxRect(.cropBox)
            ctx.beginPDFPage(PDFTools.pageInfo(size: crop.size))
            ctx.saveGState()
            ctx.translateBy(x: -crop.minX, y: -crop.minY)
            ctx.clip(to: crop)
            ctx.drawPDFPage(page)
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        try restoreTurnsAndLinks(from: src, to: dst)
    }

    /// Moves a point of the original page onto its redraw, whose crop box starts at (0, 0).
    private static func redrawTransform(for page: PDFPage) -> CGAffineTransform {
        let crop = page.bounds(for: .cropBox)
        return CGAffineTransform(translationX: -crop.minX, y: -crop.minY)
    }

    static func filterProperties(_ step: Step) -> [String: Any] {
        [
            "Domains": ["Applications": true],
            "FilterType": 1,
            "Name": "Stitch \(step.dpi) DPI",
            "FilterData": [
                "ColorSettings": [
                    "ImageSettings": [
                        "Compression Quality": step.quality,
                        "ImageCompression": "ImageJPEGCompress",
                        "ImageScaleSettings": [
                            "ImageResolution": step.dpi,
                            "ImageScaleInterpolate": true,
                            "ImageSizeMax": 100_000,
                            "ImageSizeMin": 0,
                        ] as [String: Any],
                    ] as [String: Any],
                ],
            ],
        ]
    }

    /// Redrawing drops each page's turn and its annotations: give every page its turn back, and copy the links
    /// back onto the pages they came from. Each link's rectangle and target point move with the page's crop,
    /// so links on turned or cropped pages land where they were.
    private static func restoreTurnsAndLinks(from src: URL, to dst: URL) throws {
        guard let original = PDFDocument(url: src), let shrunk = PDFDocument(url: dst) else { return }
        var added = false
        for i in 0..<min(original.pageCount, shrunk.pageCount) {
            guard let from = original.page(at: i), let to = shrunk.page(at: i) else { continue }
            let turn = ((from.rotation % 360) + 360) % 360
            if turn != 0 {
                to.rotation = turn
                added = true
            }
            let transform = redrawTransform(for: from)
            for annotation in from.annotations where annotation.type == "Link" {
                let link = PDFAnnotation(bounds: annotation.bounds.applying(transform), forType: .link, withProperties: nil)
                if let url = annotation.url {
                    link.url = url
                } else if let dest = annotation.destination, let page = dest.page,
                          let target = shrunk.page(at: original.index(for: page)) {
                    link.destination = PDFDestination(page: target, at: upright(dest.point, on: page))
                } else { continue }
                let border = PDFBorder()
                border.lineWidth = 0
                link.border = border
                to.addAnnotation(link)
                added = true
            }
        }
        if added { try PDFTools.save(shrunk, to: dst) }
    }

    /// A destination point on `page` as it sits on the page's redraw. A point with an unspecified
    /// coordinate ("keep the current x/y") is left as it is.
    private static func upright(_ point: CGPoint, on page: PDFPage) -> CGPoint {
        let unspecified = CGFloat(kPDFDestinationUnspecifiedValue)
        guard point.x != unspecified, point.y != unspecified else { return point }
        return point.applying(redrawTransform(for: page))
    }

    // MARK: split

    /// Splits into parts that each fit under `target`, named `base – Part 1 of 3.pdf` in `folder`.
    static func split(_ src: URL, target: Int64, folder: URL, base: String) throws -> [URL] {
        let doc = try PDFTools.open(src)
        // Pages are copied more than once below, and PDFKit loses the targets of links it hasn't loaded by the
        // time the first copy is saved. Reading them here loads them.
        for i in 0..<doc.pageCount { if let page = doc.page(at: i) { _ = PDFTools.pageLinks(on: page, in: doc) } }
        // Each page alone, which over-counts shared fonts, so parts come out a little under budget.
        let estimates: [Int64] = (0..<doc.pageCount).map { i in
            let single = PDFDocument()
            if let page = doc.page(at: i)?.copy() as? PDFPage { single.insert(page, at: 0) }
            return Int64(single.dataRepresentation()?.count ?? 0)
        }
        let budget = Int64(Double(target) * 0.95)
        var groups: [[Int]] = []
        var current: [Int] = []
        var used: Int64 = 0
        for (i, size) in estimates.enumerated() {
            if !current.isEmpty, used + size > budget {
                groups.append(current)
                current = []
                used = 0
            }
            current.append(i)
            used += size
        }
        if !current.isEmpty { groups.append(current) }

        // Write each part; one still over the target is halved until it fits or is a single page.
        var parts: [Data] = []
        var queue = groups
        while !queue.isEmpty {
            try Task.checkCancellation()
            let group = queue.removeFirst()
            let part = PDFDocument()
            var newPages: [Int: PDFPage] = [:]
            var links: [PDFTools.PageLink] = []
            for i in group {
                guard let page = doc.page(at: i)?.copy() as? PDFPage else { continue }
                links += PDFTools.pageLinks(on: page, in: doc)
                part.insert(page, at: part.pageCount)
                newPages[i] = page
            }
            PDFTools.retarget(links) { newPages[$0] }
            guard let data = part.dataRepresentation() else { throw PDFTools.Failure.writeFailed }
            if Int64(data.count) > target, group.count > 1 {
                let mid = group.count / 2
                queue.insert(contentsOf: [Array(group[..<mid]), Array(group[mid...])], at: 0)
            } else {
                parts.append(data)
            }
        }

        var urls: [URL] = []
        do {
            for (n, data) in parts.enumerated() {
                try Task.checkCancellation()
                let url = OutputNaming.uniqueURL(in: folder, base: "\(base) – Part \(n + 1) of \(parts.count)", ext: "pdf")
                try data.write(to: url, options: .withoutOverwriting)
                urls.append(url)
            }
        } catch {
            // Cancelled or failed partway: the parts written so far would be an incomplete set.
            for url in urls { try? FileManager.default.removeItem(at: url) }
            throw error
        }
        return urls
    }
}
