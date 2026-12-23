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

/// A bookmark in the merged PDF: one per source file, pointing at its first page, with that file's own
/// bookmarks under it (or, for a single file, its own bookmarks alone).
struct OutlineEntry: Sendable, Equatable {
    let title: String
    let pageIndex: Int
    var children: [OutlineEntry] = []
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
    /// page, holding that file's own bookmarks; with one file, just its own bookmarks. They're added at the
    /// very end, after OCR and shrinking, which would otherwise drop them.
    static func assemble(_ pages: [PageRef], sources: [UUID: PreparedFile], to dst: URL) throws -> [OutlineEntry] {
        var docs: [UUID: PDFDocument] = [:]
        let out = PDFDocument()
        var outline: [OutlineEntry] = []
        var seen = Set<UUID>()
        var newPages: [PageRef: PDFPage] = [:]
        var placed: [PageRef: Int] = [:]
        var order: [UUID] = []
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
                order.append(ref.fileID)
            }
            links.append((ref.fileID, pageLinks(on: page, in: doc)))
            if placed[ref] == nil { placed[ref] = out.pageCount }
            out.insert(page, at: out.pageCount)
            newPages[ref] = page
        }
        for (fileID, links) in links {
            retarget(links) { newPages[PageRef(fileID: fileID, index: $0)] }
        }
        guard out.write(to: dst) else { throw Failure.writeFailed }
        // Each file's own bookmarks, sent to where their pages went; ones whose page was left out are dropped
        // (their children move up).
        for (n, fileID) in order.enumerated() {
            guard let doc = docs[fileID] else { continue }
            outline[n].children = ownBookmarks(doc.outlineRoot, in: doc) { placed[PageRef(fileID: fileID, index: $0)] }
        }
        if outline.count == 1 { return outline[0].children }
        return outline
    }

    private static func ownBookmarks(_ item: PDFOutline?, in doc: PDFDocument, at newIndex: (Int) -> Int?) -> [OutlineEntry] {
        guard let item else { return [] }
        return (0..<item.numberOfChildren).flatMap { i -> [OutlineEntry] in
            guard let child = item.child(at: i) else { return [] }
            let children = ownBookmarks(child, in: doc, at: newIndex)
            let dest = child.destination ?? (child.action as? PDFActionGoTo)?.destination
            guard let page = dest?.page, let index = newIndex(doc.index(for: page)) else { return children }
            return [OutlineEntry(title: child.label ?? "", pageIndex: index, children: children)]
        }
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
        func add(_ entries: [OutlineEntry], to parent: PDFOutline) {
            for entry in entries {
                guard let page = doc.page(at: entry.pageIndex) else { continue }
                let item = PDFOutline()
                item.label = entry.title
                let box = page.bounds(for: .cropBox)
                item.destination = PDFDestination(page: page, at: CGPoint(x: box.minX, y: box.maxY))
                parent.insertChild(item, at: parent.numberOfChildren)
                add(entry.children, to: item)
            }
        }
        add(entries, to: root)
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

    // MARK: annotations

    /// True when one of `pages` (0-based; all when nil) carries an annotation other than a link or a popup:
    /// a form field, comment, highlight, ink signature… which `draw` doesn't draw.
    static func hasDrawnAnnotations(_ doc: CGPDFDocument, pages: [Int]? = nil) -> Bool {
        let indexes = pages ?? Array(0..<doc.numberOfPages)
        for index in indexes {
            guard let dict = doc.page(at: index + 1)?.dictionary else { continue }
            var annots: CGPDFArrayRef?
            guard CGPDFDictionaryGetArray(dict, "Annots", &annots), let annots else { continue }
            for i in 0..<CGPDFArrayGetCount(annots) {
                var annot: CGPDFDictionaryRef?
                guard CGPDFArrayGetDictionary(annots, i, &annot), let annot else { continue }
                var subtype: UnsafePointer<CChar>?
                guard CGPDFDictionaryGetName(annot, "Subtype", &subtype), let subtype else { return true }
                if !["Link", "Popup"].contains(String(cString: subtype)) { return true }
            }
        }
        return false
    }

    /// Redrawing a page with `draw` keeps its content only. For steps that redraw (shrink, OCR), this
    /// writes a copy of `src` into `workDir` with every annotation but links drawn into the page content
    /// (MuPDF's bake: filled fields, comments, signatures stay visible). Returns nil when none of `pages`
    /// has such an annotation, or the file needs a password MuPDF wasn't given: draw `src` as it is.
    static func flattenedCopy(of src: URL, pages: [Int]? = nil, workDir: URL) throws -> URL? {
        guard let cg = CGPDFDocument(src as CFURL), hasDrawnAnnotations(cg, pages: pages) else { return nil }
        let doc: MuPDFDocument
        do {
            doc = try MuPDFDocument(url: src)
        } catch MuPDFDocument.Failure.needsPassword {
            return nil
        }
        try doc.bake()
        let out = workDir.appendingPathComponent("flattened-\(UUID().uuidString).pdf")
        try doc.save(to: out)
        return out
    }

    static func pageInfo(size: CGSize) -> CFDictionary {
        var box = CGRect(origin: .zero, size: size)
        return [kCGPDFContextMediaBox: NSData(bytes: &box, length: MemoryLayout<CGRect>.size)] as CFDictionary
    }
}
