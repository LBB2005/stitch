import CoreGraphics
import CoreText
import Foundation

/// CSV/TSV → PDF table pages, drawn by Stitch itself so it works without LibreOffice. Columns always fit
/// the page width: a table too wide for a portrait page turns landscape, then its text shrinks (never below
/// `minFontSize`), then its widest columns wrap; one too wide for that is drawn in bands of columns. Long tables run onto more pages with the header row
/// repeated. The text stays real text, so it can be selected and read by AI chats.
enum CSVConverter {
    enum Failure: LocalizedError {
        case unreadable(String)
        case empty(String)
        case tooLarge(String)

        var errorDescription: String? {
            switch self {
            case .unreadable(let name): "Couldn't read \(name)."
            case .empty(let name): "\(name) has no rows."
            case .tooLarge(let name): "\(name) is too big a table to turn into pages."
            }
        }
    }

    static let fontSize: CGFloat = 9
    static let minFontSize: CGFloat = 6
    static let margin: CGFloat = 28
    /// A column's natural width is capped at this (at `fontSize`); longer text wraps inside it.
    static let maxColumnWidth: CGFloat = 220
    /// Rows measured to find each column's natural width; enough to be representative, quick on big files.
    static let sampleRows = 1000
    /// Rows × columns above this are refused: a file made of one very wide row and many short ones would
    /// otherwise be padded out to billions of cells.
    static let maxCells = 2_000_000

    static func writePDF(from src: URL, to dst: URL) throws {
        guard let data = try? Data(contentsOf: src), let text = decode(data) else {
            throw Failure.unreadable(src.lastPathComponent)
        }
        let parsed = parse(text, delimiter: delimiter(for: src, text: text))
        guard parsed.count * (parsed.map(\.count).max() ?? 0) <= maxCells else { throw Failure.tooLarge(src.lastPathComponent) }
        let rows = clean(parsed)
        guard !rows.isEmpty else { throw Failure.empty(src.lastPathComponent) }
        try draw(Table(rows: rows), title: src.lastPathComponent, to: dst)
    }

    // MARK: reading

    /// UTF-8 (with or without a BOM) or UTF-16 with a BOM; anything else is Windows Latin 1 (Excel's "CSV" on
    /// Windows), or Mac Roman (Excel for Mac's) when that reads with fewer oddities. Binary files are refused.
    static func decode(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if data.prefix(4096).contains(0) { return nil }
        var text = String(data: data, encoding: .utf8)
        if text == nil {
            let windows = String(data: data, encoding: .windowsCP1252)
            if let mac = String(data: data, encoding: .macOSRoman),
               oddities(mac) < windows.map(oddities) ?? Int.max {
                text = mac
            } else {
                text = windows ?? String(data: data, encoding: .isoLatin1)
            }
        }
        return text.map { $0.hasPrefix("\u{FEFF}") ? String($0.dropFirst()) : $0 }
    }

    /// How many of a decoding's non-ASCII characters look like the wrong decoding: a capital inside a
    /// lowercase word ("RenŽe", "ZŸrich"), a lowercase letter stuck to a capital, an en dash between letters
    /// ("Espa–a"), or a stray symbol. Accented letters, curly quotes and dashes in their usual places don't count.
    static func oddities(_ text: String) -> Int {
        let usual: Set<Character> = ["’", "‘", "“", "”", "–", "—", "…", "•", "€", "°", "£", "¢", "©", "®", "™", "«", "»",
                                     "·", "§", "¶", "±", "×", "÷", "¼", "½", "¾", "²", "³", "µ", "¿", "¡", "\u{00A0}"]
        let chars = Array(text.prefix(200_000))
        var count = 0
        for (i, c) in chars.enumerated() where !c.isASCII {
            let prev = i > 0 ? chars[i - 1] : nil, next = i + 1 < chars.count ? chars[i + 1] : nil
            if c.isLetter {
                if c.isUppercase, prev?.isLowercase == true { count += 1 }
                else if c.isUppercase, prev?.isLetter == true, next?.isLowercase == true { count += 1 }
                else if c.isLowercase, next?.isUppercase == true { count += 1 }
            } else if c == "–", prev?.isLetter == true, next?.isLetter == true {
                count += 1
            } else if !usual.contains(c) {
                count += 1
            }
        }
        return count
    }

    /// Tab for .tsv/.tab; otherwise Excel's `sep=;` line if there is one, else whichever of comma,
    /// semicolon and tab appears most in the first line (semicolons are common in European exports).
    static func delimiter(for url: URL, text: String) -> Unicode.Scalar {
        if ["tsv", "tab"].contains(url.pathExtension.lowercased()) { return "\t" }
        let firstLine = text.prefix { $0 != "\n" && $0 != "\r" && $0 != "\r\n" }
        if firstLine.lowercased().hasPrefix("sep="), let sep = firstLine.unicodeScalars.dropFirst(4).first {
            return sep
        }
        var counts: [Unicode.Scalar: Int] = [",": 0, ";": 0, "\t": 0]
        var quoted = false
        for c in firstLine.unicodeScalars {
            if c == "\"" { quoted.toggle() } else if !quoted, counts[c] != nil { counts[c]! += 1 }
        }
        let best = counts.max { $0.value < $1.value || ($0.value == $1.value && $1.key == ",") }!
        return best.value > 0 ? best.key : ","
    }

    /// RFC 4180: quoted fields may hold delimiters, line breaks and doubled quotes; rows end with LF, CRLF or CR.
    static func parse(_ text: String, delimiter: Unicode.Scalar) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var quoted = false
        var atFieldStart = true
        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let c = scalars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < scalars.count, scalars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(c)
                }
            } else if c == "\"", atFieldStart {
                quoted = true
                atFieldStart = false
            } else if c == delimiter {
                row.append(String(field))
                field = String.UnicodeScalarView()
                atFieldStart = true
            } else if c == "\n" || c == "\r" {
                row.append(String(field))
                rows.append(row)
                row = []
                field = String.UnicodeScalarView()
                atFieldStart = true
                if c == "\r", i + 1 < scalars.count, scalars[i + 1] == "\n" { i += 1 }
            } else {
                field.append(c)
                atFieldStart = false
            }
            i += 1
        }
        if !row.isEmpty || !field.isEmpty {
            row.append(String(field))
            rows.append(row)
        }
        return rows
    }

    /// Drops Excel's `sep=` line, blank rows and columns that are empty all the way down, and pads short rows.
    static func clean(_ parsed: [[String]]) -> [[String]] {
        var rows = parsed
        if let first = rows.first, first.count <= 2, first[0].lowercased().hasPrefix("sep=") { rows.removeFirst() }
        rows.removeAll { $0.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
        let used = rows.map { row in row.lastIndex { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map { $0 + 1 } ?? 0 }
        let columns = used.max() ?? 0
        return rows.map { row in
            let row = Array(row.prefix(columns))
            return row + Array(repeating: "", count: columns - row.count)
        }
    }

    // MARK: layout

    struct Table {
        let header: [String]
        let body: [[String]]
        var columnCount: Int { header.count }

        init(rows: [[String]]) {
            header = rows[0]
            body = Array(rows.dropFirst())
        }

        init(header: [String], body: [[String]]) {
            self.header = header
            self.body = body
        }

        /// Just these columns, every row.
        func columns(_ range: Range<Int>) -> Table {
            Table(rows: [Array(header[range])] + body.map { Array($0[range]) })
        }
    }

    struct Layout: Equatable {
        var pageSize: CGSize
        var fontSize: CGFloat
        var columnWidths: [CGFloat]
        var rightAligned: [Bool]
        var headerHeight: CGFloat
        var rowHeights: [CGFloat]
        /// Body rows on each page.
        var pages: [Range<Int>]

        var landscape: Bool { pageSize.width > pageSize.height }
        var padX: CGFloat { fontSize * 0.45 }
        var padY: CGFloat { fontSize * 0.3 }
        var lineHeight: CGFloat { (fontSize * 1.25).rounded(.up) }
        var footerHeight: CGFloat { 18 }
        var bodyTop: CGFloat { pageSize.height - CSVConverter.margin - headerHeight }
        var bodyBottom: CGFloat { CSVConverter.margin + footerHeight }
    }

    /// A4, or US Letter where that's the local paper size. Portrait unless the table is too wide for it.
    static var portraitPage: CGSize {
        Locale.current.measurementSystem == .us ? CGSize(width: 612, height: 792) : CGSize(width: 595, height: 842)
    }

    /// Each column's natural width at `size` (padding included, capped at `maxColumnWidth` scaled), and the
    /// narrowest it can be without breaking a word: in the body only, or the header too. Measured at the size
    /// itself: the system font is relatively wider at small sizes, so widths don't scale down exactly.
    private static func measure(_ table: Table, size: CGFloat = fontSize)
        -> (natural: [CGFloat], bodyWords: [CGFloat], allWords: [CGFloat]) {
        let font = CSVConverter.font(size, bold: false)
        let bold = CSVConverter.font(size, bold: true)
        let sample = table.body.prefix(sampleRows)
        let pad = size * 0.45 * 2
        let cap = maxColumnWidth * size / fontSize
        let natural = (0..<table.columnCount).map { c in
            max(size * 2, min(cap, max(width(table.header[c], bold), sample.map { width($0[c], font) }.max() ?? 0)) + pad)
        }
        // One point spare: a frame exactly as wide as a word can still break it.
        let bodyWords = (0..<table.columnCount).map { c in
            min(natural[c], (sample.map { longestWord($0[c], font) }.max() ?? 0) + pad + 1)
        }
        let allWords = (0..<table.columnCount).map { c in
            min(natural[c], max(bodyWords[c], longestWord(table.header[c], bold) + pad + 1))
        }
        return (natural, bodyWords, allWords)
    }

    /// The table's columns in bands, each as wide as fits across a landscape page at `minFontSize` without breaking
    /// a word in the body. Most tables are one band; a wider one is drawn band by band, each on pages of its own.
    static func bands(_ table: Table, portrait: CGSize = portraitPage) -> [Range<Int>] {
        let words = measure(table, size: minFontSize).bodyWords
        let available = max(portrait.width, portrait.height) - 2 * margin
        var bands: [Range<Int>] = []
        var start = 0, sum: CGFloat = 0
        for (c, w) in words.enumerated() {
            if sum + w > available, c > start {
                bands.append(start..<c)
                start = c
                sum = 0
            }
            sum += w
        }
        bands.append(start..<words.count)
        return bands
    }

    static func layout(_ table: Table, portrait: CGSize = portraitPage) -> Layout {
        let sample = table.body.prefix(sampleRows)
        var measured = measure(table)
        let total = measured.natural.reduce(0, +)

        var page = portrait
        var size = fontSize
        if total > portrait.width - 2 * margin {
            page = CGSize(width: portrait.height, height: portrait.width)
            size = max(minFontSize, min(fontSize, (fontSize * (page.width - 2 * margin) / total * 2).rounded(.down) / 2))
        }
        let available = page.width - 2 * margin
        if size != fontSize { measured = measure(table, size: size) }
        // Smaller text before words break: numbers split a digit or two per line are unreadable.
        while size > minFontSize, measured.bodyWords.reduce(0, +) > available {
            size = max(minFontSize, size - 0.5)
            measured = measure(table, size: size)
        }
        let floors = [measured.allWords, measured.bodyWords].first { $0.reduce(0, +) <= available } ?? []
        let widths = fit(measured.natural, floors: floors, into: available)
        let rightAligned = (0..<table.columnCount).map { c in
            let values = sample.map { $0[c].trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return !values.isEmpty && values.filter(isNumeric).count * 5 >= values.count * 4
        }

        let layout = Layout(pageSize: page, fontSize: size, columnWidths: widths, rightAligned: rightAligned,
                            headerHeight: 0, rowHeights: [], pages: [])
        return paginate(table, layout)
    }

    /// Row heights and the rows on each page, for `layout`'s widths and font.
    static func paginate(_ table: Table, _ base: Layout) -> Layout {
        var layout = base
        layout.pages = []
        let maxRow = layout.pageSize.height - 2 * margin - layout.footerHeight
        layout.headerHeight = min(maxRow / 3, rowHeight(table.header, layout, bold: true))
        layout.rowHeights = table.body.map { min(maxRow - layout.headerHeight, rowHeight($0, layout, bold: false)) }

        var start = 0
        var y = layout.bodyTop
        for (r, h) in layout.rowHeights.enumerated() {
            if y - h < layout.bodyBottom, r > start {
                layout.pages.append(start..<r)
                start = r
                y = layout.bodyTop
            }
            y -= h
        }
        layout.pages.append(start..<table.body.count)
        return layout
    }

    /// A row taller than a page would be cut at the page's height (and its text lost), so it becomes several
    /// rows: each tall cell is cut where its text fills a page-high cell, and the pieces go on in the rows below.
    static func splitTallRows(_ table: Table, _ layout: Layout) -> Table {
        let room = layout.pageSize.height - 2 * margin - layout.footerHeight - layout.headerHeight
        guard table.body.contains(where: { rowHeight($0, layout, bold: false) > room }) else { return table }
        let font = CSVConverter.font(layout.fontSize, bold: false)
        var body: [[String]] = []
        for row in table.body {
            guard rowHeight(row, layout, bold: false) > room else {
                body.append(row)
                continue
            }
            let pieces = row.enumerated().map { c, text -> [String] in
                let cell = CGSize(width: layout.columnWidths[c] - 2 * layout.padX, height: room - 2 * layout.padY)
                return pages(of: text, font: font, right: layout.rightAligned[c], cell: cell)
            }
            let count = pieces.map(\.count).max() ?? 1
            for i in 0..<count { body.append(pieces.map { i < $0.count ? $0[i] : "" }) }
        }
        return Table(header: table.header, body: body)
    }

    /// `text` cut into the pieces that each fill a cell of this size, as drawing it would.
    private static func pages(of text: String, font: CTFont, right: Bool, cell: CGSize) -> [String] {
        guard !text.isEmpty else { return [""] }
        let ns = text as NSString
        var pieces: [String] = []
        var start = 0
        while start < ns.length {
            let rest = ns.substring(from: start)
            let framesetter = CTFramesetterCreateWithAttributedString(attributed(rest, font, right: right))
            let path = CGPath(rect: CGRect(origin: .zero, size: cell), transform: nil)
            let visible = CTFrameGetVisibleStringRange(CTFramesetterCreateFrame(framesetter, CFRange(), path, nil))
            let length = visible.length > 0 ? visible.length : (rest as NSString).length
            pieces.append((rest as NSString).substring(to: length).trimmingCharacters(in: .whitespacesAndNewlines))
            start += length
        }
        return pieces
    }

    /// Every column gets its floor (when given), then the room left goes to the columns that want more:
    /// those wanting less than an equal share get all of it, the rest split what's left equally (and wrap).
    static func fit(_ natural: [CGFloat], floors: [CGFloat] = [], into width: CGFloat) -> [CGFloat] {
        guard natural.reduce(0, +) > width else { return natural }
        if !floors.isEmpty {
            let extra = fit(zip(natural, floors).map { $0 - $1 }, into: width - floors.reduce(0, +))
            return zip(floors, extra).map { $0 + $1 }
        }
        var widths = natural
        var remaining = width
        var open = Array(natural.indices)
        while !open.isEmpty {
            let share = remaining / CGFloat(open.count)
            let small = open.filter { natural[$0] <= share }
            if small.isEmpty {
                for c in open { widths[c] = share }
                break
            }
            for c in small { remaining -= natural[c] }
            open.removeAll { small.contains($0) }
        }
        return widths
    }

    private static func rowHeight(_ row: [String], _ layout: Layout, bold: Bool) -> CGFloat {
        let font = CSVConverter.font(layout.fontSize, bold: bold)
        var lines = 1
        for (c, text) in row.enumerated() where !text.isEmpty {
            let room = layout.columnWidths[c] - 2 * layout.padX
            // No glyph is wider than 1 em, so short single-line text needs no measuring.
            if !text.contains(where: \.isNewline), CGFloat(text.count) * layout.fontSize <= room { continue }
            let framesetter = CTFramesetterCreateWithAttributedString(attributed(text, font, right: false))
            let fitted = CTFramesetterSuggestFrameSizeWithConstraints(
                framesetter, CFRange(), nil, CGSize(width: room, height: .greatestFiniteMagnitude), nil)
            lines = max(lines, Int((fitted.height / layout.lineHeight).rounded(.up)))
        }
        return CGFloat(lines) * layout.lineHeight + 2 * layout.padY
    }

    /// Amounts like 12, -4.50, 1,200.00, $5, (3.1) and 12% — not dates, codes or phone numbers.
    static func isNumeric(_ text: String) -> Bool {
        text.wholeMatch(of: /[-+(]?[$€£¥]?\d[\d,. ]*%?\)?/) != nil
    }

    // MARK: drawing

    private static func draw(_ table: Table, title: String, to dst: URL) throws {
        let bands = bands(table)
        let parts = bands.map { range in
            var part = bands.count == 1 ? table : table.columns(range)
            var laid = layout(part)
            let split = splitTallRows(part, laid)
            if split.body.count != part.body.count {
                part = split
                laid = paginate(split, laid)
            }
            return (range: range, table: part, layout: laid)
        }
        let pageCount = parts.reduce(0) { $0 + $1.layout.pages.count }
        var box = CGRect(origin: .zero, size: parts[0].layout.pageSize)
        let info = [kCGPDFContextTitle: title] as CFDictionary
        guard let ctx = CGContext(dst as CFURL, mediaBox: &box, info) else {
            throw Failure.unreadable(title)
        }
        var n = 0
        for part in parts {
            let label = bands.count == 1 ? nil : "columns \(part.range.lowerBound + 1)–\(part.range.upperBound)"
            try drawPages(part.table, layout: part.layout, title: title, band: label, first: &n, of: pageCount, in: ctx)
        }
        ctx.closePDF()
    }

    private static func drawPages(_ table: Table, layout: Layout, title: String, band: String?, first n: inout Int,
                                  of pageCount: Int, in ctx: CGContext) throws {
        let font = CSVConverter.font(layout.fontSize, bold: false)
        let bold = CSVConverter.font(layout.fontSize, bold: true)
        let tableWidth = layout.columnWidths.reduce(0, +)
        let grid = CGColor(gray: 0.78, alpha: 1)
        var media = CGRect(origin: .zero, size: layout.pageSize)
        let pageInfo = [kCGPDFContextMediaBox: Data(bytes: &media, count: MemoryLayout<CGRect>.size)] as CFDictionary

        for rows in layout.pages {
            try Task.checkCancellation()
            ctx.beginPDFPage(pageInfo)
            var y = layout.pageSize.height - margin
            ctx.setFillColor(CGColor(gray: 0.92, alpha: 1))
            ctx.fill(CGRect(x: margin, y: y - layout.headerHeight, width: tableWidth, height: layout.headerHeight))
            drawRow(table.header, top: y, height: layout.headerHeight, font: bold, layout: layout, in: ctx)
            y -= layout.headerHeight
            var lines = [y]
            for r in rows {
                drawRow(table.body[r], top: y, height: layout.rowHeights[r], font: font, layout: layout, in: ctx)
                y -= layout.rowHeights[r]
                lines.append(y)
            }

            ctx.setStrokeColor(grid)
            ctx.setLineWidth(0.5)
            let top = layout.pageSize.height - margin
            ctx.stroke(CGRect(x: margin, y: y, width: tableWidth, height: top - y))
            for line in lines { ctx.strokeLineSegments(between: [CGPoint(x: margin, y: line), CGPoint(x: margin + tableWidth, y: line)]) }
            var x = margin
            for w in layout.columnWidths.dropLast() {
                x += w
                ctx.strokeLineSegments(between: [CGPoint(x: x, y: top), CGPoint(x: x, y: y)])
            }

            if pageCount > 1 {
                let footer = attributed([title, band, "page \(n + 1) of \(pageCount)"].compactMap { $0 }.joined(separator: " · "),
                                        CSVConverter.font(7, bold: false), right: false, gray: 0.45)
                let line = CTLineCreateWithAttributedString(footer)
                let w = CTLineGetTypographicBounds(line, nil, nil, nil)
                ctx.textPosition = CGPoint(x: (layout.pageSize.width - w) / 2, y: margin)
                CTLineDraw(line, ctx)
            }
            ctx.endPDFPage()
            n += 1
        }
    }

    private static func drawRow(_ row: [String], top: CGFloat, height: CGFloat, font: CTFont, layout: Layout,
                                in ctx: CGContext) {
        var x = margin
        for (c, text) in row.enumerated() {
            let w = layout.columnWidths[c]
            defer { x += w }
            guard !text.isEmpty else { continue }
            let cell = CGRect(x: x + layout.padX, y: top - height + layout.padY,
                              width: w - 2 * layout.padX, height: height - 2 * layout.padY)
            let string = attributed(text, font, right: layout.rightAligned[c])
            let path = CGPath(rect: cell.insetBy(dx: 0, dy: -1), transform: nil)
            let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(string), CFRange(), path, nil)
            ctx.saveGState()
            ctx.clip(to: cell.insetBy(dx: -layout.padX / 2, dy: -layout.padY))
            CTFrameDraw(frame, ctx)
            ctx.restoreGState()
        }
    }

    // MARK: text

    private static func font(_ size: CGFloat, bold: Bool) -> CTFont {
        CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    private static func width(_ text: String, _ font: CTFont) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return text.split(whereSeparator: \.isNewline).map { line in
            CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed(String(line), font, right: false)),
                                               nil, nil, nil))
        }.max() ?? 0
    }

    private static func longestWord(_ text: String, _ font: CTFont) -> CGFloat {
        // A point to spare: a word exactly as wide as its column still gets broken.
        (text.split(whereSeparator: { $0.isWhitespace }).map { width(String($0), font) }.max() ?? 0).rounded(.up) + 1
    }

    private static func attributed(_ text: String, _ font: CTFont, right: Bool, gray: CGFloat = 0) -> CFAttributedString {
        var alignment: CTTextAlignment = right ? .right : .left
        var breakMode: CTLineBreakMode = .byWordWrapping
        let style = withUnsafeBytes(of: &alignment) { a in
            withUnsafeBytes(of: &breakMode) { b in
                let settings = [
                    CTParagraphStyleSetting(spec: .alignment, valueSize: a.count, value: a.baseAddress!),
                    CTParagraphStyleSetting(spec: .lineBreakMode, valueSize: b.count, value: b.baseAddress!),
                ]
                return CTParagraphStyleCreate(settings, settings.count)
            }
        }
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: CGColor(gray: gray, alpha: 1),
            kCTParagraphStyleAttributeName: style,
        ]
        return CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)
    }
}
