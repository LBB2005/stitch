import Foundation
import PDFKit

/// The pages Ask AI sends: each page's text as the viewer shows it, with scanned pages (no text layer) read
/// with OCR on this Mac first. Only in memory: the file isn't changed.
enum AIPages {
    /// Scanned pages read per request, at most: about a second each, so a 300-page scan doesn't stall the panel.
    static let scanLimit = 40

    /// Reads the PDF at `url`: every page, or only the 1-based pages in `only` (the others aren't read or
    /// scanned). `progress(done, total)` is called before each scanned page is read. Stops early, returning what
    /// it has, when the task is cancelled.
    nonisolated static func read(url: URL, password: String?, limit: Int = scanLimit, only: Set<Int>? = nil,
                                 covers: [Int: [CGRect]] = [:],
                                 progress: @Sendable (Int, Int) -> Void = { _, _ in }) async -> [AIAnalysis.Page] {
        guard let doc = PDFDocument(url: url) else { return [] }
        if doc.isLocked, let password { doc.unlock(withPassword: password) }
        let wanted = { (i: Int) in only?.contains(i + 1) ?? true }
        let scans = Array(OCRService.pagesNeedingOCR(doc, url: url).filter(wanted).prefix(max(limit, 0)))
        var pages: [AIAnalysis.Page] = []
        for i in 0..<doc.pageCount where wanted(i) {
            guard let page = doc.page(at: i) else { continue }
            let hidden = covers[i] ?? []
            let own = text(of: page, without: hidden)
            if let k = scans.firstIndex(of: i), !Task.isCancelled {
                progress(k, scans.count)
                // Covered parts are painted white first, as Save removes them, so OCR can't read them.
                if let cg = page.pageRef, let image = OCRService.render(cg, covering: hidden),
                   let lines = try? OCRService.recognize(image), !lines.isEmpty {
                    pages.append(AIAnalysis.Page(number: i + 1, text: lines.map(\.text).joined(separator: "\n"),
                                                 fromScan: true))
                    continue
                }
            }
            pages.append(AIAnalysis.Page(number: i + 1, text: own))
        }
        return pages
    }

    /// The page's text less what's under `covers` (rects in the page's user space, as overlays are).
    nonisolated static func text(of page: PDFPage, without covers: [CGRect]) -> String {
        let all = page.string ?? ""
        guard !covers.isEmpty, !all.isEmpty else { return all }
        let ns = all as NSString
        return uncovered(ns, in: NSRange(location: 0, length: ns.length), on: page, covers: covers)
    }

    /// The selected text less what's under `covers` (0-based page → user-space rects).
    nonisolated static func text(of selection: PDFSelection, in document: PDFDocument, without covers: [Int: [CGRect]]) -> String {
        let all = selection.string ?? ""
        let touched = selection.pages.contains { page in
            let box = selection.bounds(for: page)
            return (covers[document.index(for: page)] ?? []).contains { $0.intersects(box) }
        }
        guard touched else { return all }
        return selection.selectionsByLine().map { line in
            line.pages.map { page in
                let hidden = covers[document.index(for: page)] ?? []
                let ns = (page.string ?? "") as NSString
                return (0..<line.numberOfTextRanges(on: page)).map { i in
                    let range = line.range(at: i, on: page)
                    guard range.location != NSNotFound, NSMaxRange(range) <= ns.length else { return "" }
                    return hidden.isEmpty ? ns.substring(with: range) : uncovered(ns, in: range, on: page, covers: hidden)
                }.joined()
            }.joined()
        }.joined(separator: "\n")
    }

    /// The characters of `text` in `range` whose middle isn't under one of `covers`. Spaces and line breaks
    /// stay, so the words either side don't run together.
    private nonisolated static func uncovered(_ text: NSString, in range: NSRange, on page: PDFPage, covers: [CGRect]) -> String {
        var kept = ""
        text.enumerateSubstrings(in: range, options: .byComposedCharacterSequences) { piece, at, _, _ in
            guard let piece else { return }
            if piece.unicodeScalars.allSatisfy({ CharacterSet.whitespacesAndNewlines.contains($0) }) {
                kept += piece
                return
            }
            // PDFKit gives some characters no box (the rest of a line after a ligature) or a flat one (some
            // Times letters): their one-character selection has the right one. Where neither says where a
            // character is, it's left out: this page has a white box, and it might be under it.
            var box = page.characterBounds(at: at.location)
            if box.width <= 0 || box.height <= 0 {
                box = page.selection(for: NSRange(location: at.location, length: at.length))?.bounds(for: page) ?? .null
            }
            guard !box.isNull, box.width > 0 || box.height > 0 else { return }
            let middle = CGPoint(x: box.midX, y: box.midY)
            if !covers.contains(where: { $0.contains(middle) }) { kept += piece }
        }
        return kept
    }

    /// What's done on this copy, for What to do: the labels of text and choice fields filled in (never their
    /// values), the pages with ticked boxes (a box's label can be its answer, "Tobacco use: Yes"), and the pages
    /// with a signature or initials placed. Only the pages being sent (`only`: display numbers from 1, nil for
    /// all), and nothing under a white box. Pages as the viewer numbers them. `document` nil: it has no form
    /// fields, so its pages aren't walked (a long PDF would hold up the window).
    static func done(in document: PDFDocument?, overlays: [Overlay], covers: [Int: [CGRect]], only: Set<Int>?) -> AIAnalysis.Done {
        var done = AIAnalysis.Done()
        var ticked = Set<Int>()
        for i in 0..<(document?.pageCount ?? 0) where only?.contains(i + 1) ?? true {
            guard let page = document?.page(at: i) else { continue }
            let hidden = covers[i] ?? []
            var seen = Set<String>()
            for a in page.annotations where FormBridge.isWidget(a) {
                guard !hidden.contains(where: { $0.contains(CGPoint(x: a.bounds.midX, y: a.bounds.midY)) }) else { continue }
                switch a.widgetFieldType {
                case .text, .choice:
                    guard !(a.widgetStringValue ?? "").isEmpty else { continue }
                    let tip = a.toolTip ?? ""
                    let label = (tip.isEmpty ? (a.fieldName ?? "").replacingOccurrences(of: "_", with: " ") : tip)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !label.isEmpty, done.fields.count < 200, seen.insert(label).inserted else { continue }
                    done.fields.append(AIAnalysis.Done.Field(label: String(label.prefix(80)), page: i + 1))
                case .button:
                    if a.buttonWidgetState == .onState,
                       a.widgetControlType == .checkBoxControl || a.widgetControlType == .radioButtonControl {
                        ticked.insert(i + 1)
                    }
                default:
                    break
                }
            }
        }
        done.ticked = ticked.sorted()
        let sent = { (page: Int) in only?.contains(page + 1) ?? true }
        done.signatures = Set(overlays.compactMap { if case .signature = $0.kind, sent($0.page) { $0.page + 1 } else { nil } }).sorted()
        done.initials = Set(overlays.compactMap { if case .initials = $0.kind, sent($0.page) { $0.page + 1 } else { nil } }).sorted()
        return done
    }

    /// The white text boxes on each page (0-based, as the viewer numbers them): Save redacts what's under them.
    nonisolated static func covers(in overlays: [Overlay]) -> [Int: [CGRect]] {
        overlays.reduce(into: [:]) { covers, overlay in
            if case .text(let box) = overlay.kind, box.whiteBackground { covers[overlay.page, default: []].append(overlay.rect) }
        }
    }
}
