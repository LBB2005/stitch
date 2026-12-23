import CoreGraphics
import Foundation

/// Something on a page you can pick up and move as one piece: a run of text (a heading, a paragraph, a
/// label), an image, or a drawing (a formula from an equation editor, a boxed figure, a table). Display
/// space (top-left origin, y down).
struct PageItem: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case text, image, drawing }

    var page: Int
    var kind: Kind
    var rect: CGRect
    /// The text in it, if any (for History: “Moved "Sample Mean"”).
    var text: String

    /// What History calls it.
    var label: String {
        switch kind {
        case .text: HistoryLog.quote(text)
        case .image: text.isEmpty ? "an image" : "an image with \(HistoryLog.quote(text))"
        case .drawing: "a drawing"
        }
    }
}

/// A piece of a page moved somewhere else on it, or removed. `source` is where it was in the original
/// (display space); `offset` is how far it went, as the page is shown.
struct PageMove: Identifiable, Equatable, Sendable {
    let id: UUID
    var page: Int
    var source: CGRect
    var offset: CGSize
    var deleted: Bool

    init(id: UUID = UUID(), page: Int, source: CGRect, offset: CGSize, deleted: Bool = false) {
        self.id = id
        self.page = page
        self.source = source
        self.offset = offset
        self.deleted = deleted
    }

    /// Where it is now.
    var destination: CGRect { source.offsetBy(dx: offset.width, dy: offset.height) }

    /// How far text at `rect` (display space, on the original's `page`) was moved along with the piece it's in;
    /// nil when that piece was deleted. Text in no moved piece stays put.
    static func offset(of rect: CGRect, page: Int, in moves: [PageMove]) -> CGSize? {
        let move = moves.first { $0.page == page && ($0.deleted || $0.offset != .zero) && rect.intersects($0.source) }
        if move?.deleted == true { return nil }
        return move?.offset ?? .zero
    }
}

enum PageItems {
    /// How much a region reaches past its item, so the item's own edges (anti-aliasing, a frame's
    /// stroke) go with it.
    static let padding: CGFloat = 0.75

    /// Groups a page's characters, images and drawings into the pieces you'd pick up. Characters become
    /// runs (a line split where there's a wide gap, like "Sample Mean      Standard Deviation"); runs of
    /// one paragraph that sit over each other join. Then anything that overlaps joins: a formula's
    /// symbols with its fraction bars, an image with its frame.
    static func items(chars: [MuPDFDocument.Char], objects: [MuPDFDocument.PageObject], page: Int,
                      pageSize: CGSize) -> [PageItem] {
        var parts: [(kind: PageItem.Kind, rect: CGRect, text: String)] = []
        for run in textRuns(chars) { parts.append((.text, run.rect, run.text)) }
        let pageArea = max(pageSize.width * pageSize.height, 1)
        for object in objects {
            let r = object.box.standardized
            guard r.width > 0 || r.height > 0 else { continue }
            // A page-sized background, border or watermark would swallow everything it touches.
            if r.width * r.height > pageArea * 0.3 { continue }
            if r.width > pageSize.width * 0.9 || r.height > pageSize.height * 0.9 { continue }
            parts.append((object.kind == .image ? .image : .drawing, r, ""))
        }
        guard !parts.isEmpty else { return [] }

        // Union-find over overlapping parts. Text boxes are shrunk a little first: a paragraph's line box
        // can graze the next paragraph's when lines are tight.
        var parent = Array(parts.indices)
        func find(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        let probes = parts.map { part -> CGRect in
            part.kind == .text ? part.rect.insetBy(dx: 0, dy: part.rect.height * 0.12) : part.rect.insetBy(dx: -0.5, dy: -0.5)
        }
        // Sweep from left to right: each part is checked only against the parts that start before it ends, not
        // every other part (thousands of small drawings on a page froze the window). The groups are the same.
        let byX = parts.indices.sorted { probes[$0].minX < probes[$1].minX }
        for (k, i) in byX.enumerated() {
            var m = k + 1
            while m < byX.count, probes[byX[m]].minX <= probes[i].maxX {
                let j = byX[m]
                m += 1
                guard probes[i].intersects(probes[j]) else { continue }
                // Two plain text runs only join through their paragraph (`textRuns`), not by grazing.
                if parts[i].kind == .text, parts[j].kind == .text { continue }
                let a = find(i), b = find(j)
                if a != b { parent[b] = a }
            }
        }
        var groups: [Int: [Int]] = [:]
        var order: [Int] = []
        for i in parts.indices {
            let root = find(i)
            if groups[root] == nil { order.append(root) }
            groups[root, default: []].append(i)
        }
        return order.compactMap { root in
            let members = groups[root] ?? []
            let rect = members.map { parts[$0].rect }.reduce(CGRect.null) { $0.union($1) }
            let texts = members.filter { parts[$0].kind == .text }
            let text = texts.map { parts[$0].text }.joined(separator: " ")
            let kind: PageItem.Kind
            if texts.count == members.count {
                kind = .text
            } else if members.contains(where: { parts[$0].kind == .image }) {
                kind = .image
            } else {
                kind = .drawing
            }
            return PageItem(page: page, kind: kind, rect: rect, text: kind == .drawing ? "" : text)
        }
    }

    struct Run: Equatable {
        var rect: CGRect
        var text: String
        var block: Int
    }

    /// Lines split at wide gaps, then runs of the same paragraph that overlap sideways on neighbouring
    /// lines joined (a paragraph moves as one; two columns on one line don't).
    /// Invisible text (a scan's OCR layer) isn't a piece you can see, so it makes no runs.
    static func textRuns(_ chars: [MuPDFDocument.Char]) -> [Run] {
        var lines: [[MuPDFDocument.Char]] = []
        var lineIDs: [Int] = []
        for c in chars where !c.invisible {
            if let last = lineIDs.last, last == c.line { lines[lines.count - 1].append(c) } else {
                lines.append([c])
                lineIDs.append(c.line)
            }
        }
        var runs: [Run] = []
        var runLine: [Int] = []
        for (lineIndex, line) in lines.enumerated() {
            var current: (rect: CGRect, text: String, lastMaxX: CGFloat)?
            var pendingSpace = false
            func flush() {
                if let c = current, !c.text.isEmpty {
                    runs.append(Run(rect: c.rect, text: c.text, block: line.first?.block ?? 0))
                    runLine.append(lineIndex)
                }
                current = nil
            }
            for c in line {
                let isSpace = c.scalar.properties.isWhitespace
                guard !isSpace, c.box.width > 0, c.box.height > 0 else {
                    // A letter with no width is the second half of a ligature ("fi"): part of the word, not a gap.
                    if !isSpace, var cur = current {
                        if pendingSpace { cur.text.append(" ") }
                        cur.text.unicodeScalars.append(c.scalar)
                        current = cur
                        pendingSpace = false
                    } else {
                        pendingSpace = current != nil
                    }
                    continue
                }
                if let cur = current, c.box.minX - cur.lastMaxX > max(c.size, 4) * 1.6 {
                    flush()
                    pendingSpace = false
                }
                if var cur = current {
                    if pendingSpace { cur.text.append(" ") }
                    cur.text.unicodeScalars.append(c.scalar)
                    cur.rect = cur.rect.union(c.box)
                    cur.lastMaxX = max(cur.lastMaxX, c.box.maxX)
                    current = cur
                } else {
                    current = (c.box, String(Character(c.scalar)), c.box.maxX)
                }
                pendingSpace = false
            }
            flush()
        }
        // Join runs of one paragraph that overlap sideways, line to the next.
        var parent = Array(runs.indices)
        func find(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        for i in runs.indices {
            for j in runs.indices where j > i && runs[j].block == runs[i].block && abs(runLine[j] - runLine[i]) == 1 {
                let a = runs[i].rect, b = runs[j].rect
                let gap = max(a.minY, b.minY) - min(a.maxY, b.maxY)
                guard a.minX < b.maxX, b.minX < a.maxX, gap < max(a.height, b.height) else { continue }
                let x = find(i), y = find(j)
                if x != y { parent[y] = x }
            }
        }
        var merged: [Int: Run] = [:]
        var order: [Int] = []
        for i in runs.indices {
            let root = find(i)
            if var m = merged[root] {
                m.rect = m.rect.union(runs[i].rect)
                m.text += "\n" + runs[i].text
                merged[root] = m
            } else {
                merged[root] = runs[i]
                order.append(root)
            }
        }
        return order.compactMap { merged[$0] }
    }

    /// The region a move lifts: its source, grown to take in text edited inside it whose new text came
    /// out wider than the old.
    static func region(of move: PageMove, edits: [TextEdit]) -> CGRect {
        var rect = move.source
        for edit in edits where edit.page == move.page && edit.block.rect.intersects(move.source) {
            rect = rect.union(TextLayout.layout(edit).rect)
        }
        return rect.insetBy(dx: -padding, dy: -padding)
    }

    /// Applies the moves to a document that already has `edits` applied: per page, every region is lifted
    /// from the page as it is now, what was under the regions is removed, and each is drawn where it went.
    static func apply(_ moves: [PageMove], edits: [TextEdit], to doc: MuPDFDocument) throws {
        let byPage = Dictionary(grouping: moves, by: \.page)
        for page in byPage.keys.sorted() {
            try Task.checkCancellation()
            let list = (byPage[page] ?? []).filter { $0.deleted || $0.offset != .zero }
            guard !list.isEmpty else { continue }
            try doc.moveRegions(onPage: page, list.map { (region(of: $0, edits: edits), $0.offset, $0.deleted) })
        }
    }
}
