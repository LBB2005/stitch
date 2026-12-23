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
                                 progress: @Sendable (Int, Int) -> Void = { _, _ in }) async -> [AIAnalysis.Page] {
        guard let doc = PDFDocument(url: url) else { return [] }
        if doc.isLocked, let password { doc.unlock(withPassword: password) }
        let wanted = { (i: Int) in only?.contains(i + 1) ?? true }
        let scans = Array(OCRService.pagesNeedingOCR(doc, url: url).filter(wanted).prefix(max(limit, 0)))
        var pages: [AIAnalysis.Page] = []
        for i in 0..<doc.pageCount where wanted(i) {
            guard let page = doc.page(at: i) else { continue }
            let own = page.string ?? ""
            if let k = scans.firstIndex(of: i), !Task.isCancelled {
                progress(k, scans.count)
                if let cg = page.pageRef, let image = OCRService.render(cg),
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
}
