import CoreGraphics
import Foundation

/// Draws new content (edited text, signatures, text boxes) with CoreText/CoreGraphics into tiny one-page
/// PDFs in the work folder, then has MuPDF place each one on its page as a Form XObject. Fonts embed
/// automatically and signatures stay vectors.
enum StampRenderer {
    enum Failure: LocalizedError {
        case couldNotDraw

        var errorDescription: String? { "Couldn't draw the new content." }
    }

    /// A one-page PDF of `size` (y up) drawn by `body`.
    static func write(size: CGSize, to url: URL, _ body: (CGContext) -> Void) throws {
        var box = CGRect(origin: .zero, size: CGSize(width: max(size.width, 1), height: max(size.height, 1)))
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw Failure.couldNotDraw }
        ctx.beginPDFPage(nil)
        body(ctx)
        ctx.endPDFPage()
        ctx.closePDF()
    }

    /// Removes each block's old text and stamps its new text in its place. Every removal runs before any
    /// stamp is placed: MuPDF's text removal also filters Form XObjects, so a later edit's removal would
    /// erase the letters of an earlier edit's stamp that reach into its bands.
    /// Text edits and moves together, as every rebuild and save applies them. The edits' old text comes out
    /// first, then the moves lift their pieces from a page with no new text on it yet, then each edit's new text
    /// goes in, shifted with the move that took its block (or left out if that piece was deleted). So a move
    /// never takes a piece of a neighbour's new text that grew into its region.
    static func apply(_ edits: [TextEdit], moves: [PageMove], to doc: MuPDFDocument, workDir: URL) throws {
        try removeOldText(edits, from: doc)
        try PageItems.apply(moves, edits: [], to: doc)
        let live = moves.filter { $0.deleted || $0.offset != .zero }
        var placed: [(TextEdit, CGSize)] = []
        for edit in edits {
            let move = live.first { $0.page == edit.page && edit.block.rect.intersects($0.source) }
            if move?.deleted == true { continue }
            placed.append((edit, move?.offset ?? .zero))
        }
        try place(placed, on: doc, workDir: workDir)
    }

    static func apply(_ edits: [TextEdit], to doc: MuPDFDocument, workDir: URL) throws {
        try removeOldText(edits, from: doc)
        try place(edits.map { ($0, .zero) }, on: doc, workDir: workDir)
    }

    private static func removeOldText(_ edits: [TextEdit], from doc: MuPDFDocument) throws {
        for edit in edits {
            try Task.checkCancellation()
            try doc.removeText(onPage: edit.page, in: edit.block.removalRects)
        }
    }

    /// Stamps each edit's new text, moved by its display-space offset.
    private static func place(_ edits: [(TextEdit, CGSize)], on doc: MuPDFDocument, workDir: URL) throws {
        var infos: [Int: MuPDFDocument.PageInfo] = [:]
        for (edit, offset) in edits {
            try Task.checkCancellation()
            let info = try infos[edit.page] ?? doc.pageInfo(edit.page)
            infos[edit.page] = info
            var laid = TextLayout.layout(edit)
            laid.rect = laid.rect.offsetBy(dx: offset.width, dy: offset.height)
            guard laid.lines.contains(where: { !$0.text.isEmpty }) else { continue }
            // A fresh name per stamp: a rebuild and a save can render the same edit into this folder at once.
            let url = workDir.appendingPathComponent("text-\(UUID().uuidString).pdf")
            defer { try? FileManager.default.removeItem(at: url) }
            try write(size: laid.rect.size, to: url) { ctx in
                TextLayout.draw(laid, fontName: edit.block.fontName, color: edit.block.color, in: ctx)
            }
            try doc.place(url, onPage: edit.page,
                          transform: PageGeometry.stampTransform(forDisplayRect: laid.rect, toUserSpace: info.toUserSpace))
        }
    }

    /// Stamps each overlay onto its page. A text box with a white background covers what's under it, so
    /// that content (text, scan pixels, drawings) is removed from the file first, not just painted over.
    static func apply(_ overlays: [Overlay], to doc: MuPDFDocument, workDir: URL) throws {
        for overlay in overlays {
            try Task.checkCancellation()
            if case .text(let box) = overlay.kind, box.text.isEmpty, !box.whiteBackground { continue }
            if case .text(let box) = overlay.kind, box.whiteBackground {
                let info = try doc.pageInfo(overlay.page)
                try doc.redact(onPage: overlay.page, in: [overlay.rect.applying(info.toDisplay)], images: true, lineArt: true)
            }
            let url = workDir.appendingPathComponent("overlay-\(UUID().uuidString).pdf")
            defer { try? FileManager.default.removeItem(at: url) }
            try write(size: overlay.uprightSize, to: url) { overlay.drawContent(in: $0) }
            try doc.place(url, onPage: overlay.page,
                          transform: PageGeometry.uprightTransform(for: overlay.rect, rotation: overlay.rotation))
        }
    }
}
