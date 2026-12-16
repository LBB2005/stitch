import CoreGraphics
import Foundation
import PDFKit

/// A source ready to merge: the original PDF, or a temporary PDF made from an image or Office file.
struct PreparedFile: Sendable, Equatable {
    let fileID: UUID
    let pdfURL: URL
    let pageCount: Int
    let title: String
}

/// A bookmark in the merged PDF: one per source file, pointing at its first page.
struct OutlineEntry: Sendable, Equatable {
    let title: String
    let pageIndex: Int
}

enum PDFTools {
    enum Failure: LocalizedError {
        case unreadable(String)
        case locked(String)
        case writeFailed

        var errorDescription: String? {
            switch self {
            case .unreadable(let name): "Couldn't read \(name)."
            case .locked(let name): "\(name) is password-protected."
            case .writeFailed: "Couldn't write the PDF."
            }
        }
    }

    static func open(_ url: URL, name: String? = nil) throws -> PDFDocument {
        guard let doc = PDFDocument(url: url) else { throw Failure.unreadable(name ?? url.lastPathComponent) }
        if doc.isLocked { throw Failure.locked(name ?? url.lastPathComponent) }
        return doc
    }

    static func size(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? 0)
    }

    /// Copies the pages, in this order, into one new PDF. Returns a bookmark per source file at its first
    /// page (added at the very end, after OCR and shrinking, which would otherwise drop them).
    static func assemble(_ pages: [PageRef], sources: [UUID: PreparedFile], to dst: URL) throws -> [OutlineEntry] {
        var docs: [UUID: PDFDocument] = [:]
        let out = PDFDocument()
        var outline: [OutlineEntry] = []
        var seen = Set<UUID>()
        var newPages: [PageRef: PDFPage] = [:]
        var links: [(fileID: UUID, links: [PageLink])] = []
        for ref in pages {
            try Task.checkCancellation()
            guard let source = sources[ref.fileID] else { continue }
            let doc: PDFDocument
            if let open = docs[ref.fileID] {
                doc = open
            } else {
                doc = try open(source.pdfURL, name: source.title)
                docs[ref.fileID] = doc
            }
            guard let page = doc.page(at: ref.index)?.copy() as? PDFPage else { continue }
            if seen.insert(ref.fileID).inserted {
                outline.append(OutlineEntry(title: source.title, pageIndex: out.pageCount))
            }
            links.append((ref.fileID, pageLinks(on: page, in: doc)))
            out.insert(page, at: out.pageCount)
            newPages[ref] = page
        }
        for (fileID, links) in links {
            retarget(links) { newPages[PageRef(fileID: fileID, index: $0)] }
        }
        guard out.write(to: dst) else { throw Failure.writeFailed }
        return outline.count >= 2 ? outline : []
    }

    /// A link to another page of the same document, and that page's index.
    typealias PageLink = (link: PDFAnnotation, target: Int)

    /// The links on `page`, which may be a copy, to pages of `doc`. Read a copy's links before inserting it
    /// anywhere: PDFKit loads them on first use and can't find their pages once the copy has moved.
    static func pageLinks(on page: PDFPage, in doc: PDFDocument) -> [PageLink] {
        page.annotations.compactMap { link in
            guard link.type == "Link", let target = link.destination?.page else { return nil }
            return (link, doc.index(for: target))
        }
    }

    /// Sends each link to the same spot on its page in the new document, or removes it if that page isn't
    /// there. Without this PDFKit saves links on copied pages, and links to replaced ones, as links to page 1.
    static func retarget(_ links: [PageLink], to newPage: (Int) -> PDFPage?) {
        for (link, target) in links {
            guard let old = link.destination, let page = newPage(target) else {
                link.page?.removeAnnotation(link)
                continue
            }
            let new = PDFDestination(page: page, at: old.point)
            new.zoom = old.zoom
            link.destination = new
        }
    }

    /// Saves a document that was opened from disk and given new bookmarks or links.
    ///
    /// PDFKit (seen on macOS 27.2) only writes those fully when the page list changed too; otherwise it drops
    /// the bookmarks and the links' target pages without an error. Swapping two pages and back marks the list
    /// as changed and leaves the order as it was. Don't replace it with copying the pages or removing and
    /// reinserting one: those break links between pages. Not for a document with pages already inserted or
    /// removed: it doesn't need the swap, and PDFKit can throw an exception while saving.
    static func save(_ doc: PDFDocument, to dst: URL) throws {
        if doc.pageCount > 1 {
            doc.exchangePage(at: 0, withPageAt: 1)
            doc.exchangePage(at: 0, withPageAt: 1)
        }
        guard doc.write(to: dst) else { throw Failure.writeFailed }
    }

    /// Writes a copy of `src` with the bookmarks added.
    static func addOutline(_ entries: [OutlineEntry], to src: URL, writingTo dst: URL) throws {
        let doc = try open(src)
        let root = PDFOutline()
        for (i, entry) in entries.enumerated() {
            guard let page = doc.page(at: entry.pageIndex) else { continue }
            let item = PDFOutline()
            item.label = entry.title
            let box = page.bounds(for: .cropBox)
            item.destination = PDFDestination(page: page, at: CGPoint(x: box.minX, y: box.maxY))
            root.insertChild(item, at: i)
        }
        doc.outlineRoot = root
        try save(doc, to: dst)
    }

    // MARK: page geometry

    /// The page as it is displayed: crop box with its rotation applied.
    static func displaySize(of page: CGPDFPage) -> CGSize {
        let crop = page.getBoxRect(.cropBox)
        let quarterTurns = ((Int(page.rotationAngle) % 360) + 360) % 360 / 90
        return quarterTurns % 2 == 0 ? crop.size : CGSize(width: crop.height, height: crop.width)
    }

    /// Maps the page's content onto an upright `(0, 0, size)` page, applying its rotation and crop.
    static func drawingTransform(for page: CGPDFPage) -> CGAffineTransform {
        let size = displaySize(of: page)
        return page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true)
    }

    /// Draws the page's content upright into the current page of `ctx` (vectors and text stay vectors and text).
    static func draw(_ page: CGPDFPage, in ctx: CGContext) {
        ctx.saveGState()
        ctx.concatenate(drawingTransform(for: page))
        ctx.clip(to: page.getBoxRect(.cropBox))
        ctx.drawPDFPage(page)
        ctx.restoreGState()
    }

    static func pageInfo(size: CGSize) -> CFDictionary {
        var box = CGRect(origin: .zero, size: size)
        return [kCGPDFContextMediaBox: NSData(bytes: &box, length: MemoryLayout<CGRect>.size)] as CFDictionary
    }
}
