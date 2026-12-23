import CoreGraphics
import CoreText
import Foundation

/// A line of text already in the PDF, in display space (top-left origin, y down).
struct TextLine: Equatable, Sendable {
    var text: String
    var rect: CGRect
    /// Display-space y of the baseline.
    var baseline: CGFloat
    var size: CGFloat
}

/// A paragraph of text already in the PDF, as MuPDF groups it, with the style of its first letters.
struct TextBlock: Equatable, Sendable {
    var page: Int
    /// Display space.
    var rect: CGRect
    var lines: [TextLine]
    /// The installed font new text is drawn in, and whether it is the PDF's own font.
    var fontName: String
    var exactFont: Bool
    var fontSize: CGFloat
    var argb: UInt32
    /// Its lines run up or down the screen, not across (a page whose /Rotate turns upright text on its
    /// side). Lines, bands and layout here all assume left to right, so such text isn't edited in place.
    var sideways = false

    var text: String { lines.map(\.text).joined(separator: "\n") }

    /// Distance between baselines: the lower median of the gaps between lines, so a paragraph gap inside the
    /// block isn't spread over every line (one line, or no usable gap: 1.2 × the font size).
    var lineHeight: CGFloat {
        let gaps = zip(lines.dropFirst(), lines).map { $0.baseline - $1.baseline }.filter { $0 > fontSize * 0.5 }.sorted()
        guard !gaps.isEmpty else { return fontSize * 1.2 }
        return gaps[(gaps.count - 1) / 2]
    }

    var firstBaselineOffset: CGFloat { (lines.first?.baseline ?? rect.maxY) - rect.minY }

    static let sidewaysMessage = "This text runs sideways on the page, so it can't be edited in place. Cover it with a text box with a white background and type over it."

    var color: CGColor {
        CGColor(red: CGFloat((argb >> 16) & 0xFF) / 255, green: CGFloat((argb >> 8) & 0xFF) / 255,
                blue: CGFloat(argb & 0xFF) / 255, alpha: 1)
    }

    /// Thin bands through the middle of each line, just above the baseline. Text removal takes any glyph
    /// these touch, so each line's own glyphs go and the lines above and below are left alone.
    var removalRects: [CGRect] {
        lines.compactMap { line in
            guard line.rect.width > 0.6 else { return nil }
            return CGRect(x: line.rect.minX + 0.3, y: line.baseline - line.size * 0.45,
                          width: line.rect.width - 0.6, height: line.size * 0.25)
        }
    }
}

/// A change to text already in the PDF: the block it replaces and the new text (lines split by "\n").
struct TextEdit: Identifiable, Equatable, Sendable {
    let id: UUID
    var block: TextBlock
    var text: String

    init(id: UUID = UUID(), block: TextBlock, text: String) {
        self.id = id
        self.block = block
        self.text = text
    }

    var page: Int { block.page }
}

enum TextLayout {
    /// Groups MuPDF's characters into blocks and lines. Blocks with no visible characters are dropped.
    /// Invisible text (a searchable scan's OCR layer) is left out unless `includeInvisible`: editing it
    /// would stamp visible words over the scanned ones still in the image.
    static func blocks(from chars: [MuPDFDocument.Char], page: Int, includeInvisible: Bool = false) -> [TextBlock] {
        var order: [Int] = []
        var byBlock: [Int: [MuPDFDocument.Char]] = [:]
        for c in chars where includeInvisible || !c.invisible {
            if byBlock[c.block] == nil { order.append(c.block) }
            byBlock[c.block, default: []].append(c)
        }
        return order.compactMap { id -> TextBlock? in
            let chars = byBlock[id] ?? []
            var lineOrder: [Int] = []
            var byLine: [Int: [MuPDFDocument.Char]] = [:]
            for c in chars {
                if byLine[c.line] == nil { lineOrder.append(c.line) }
                byLine[c.line, default: []].append(c)
            }
            let lines = lineOrder.compactMap { lineID -> TextLine? in
                let cs = byLine[lineID] ?? []
                let visible = cs.filter { !$0.scalar.properties.isWhitespace }
                guard let first = visible.first else { return nil }
                var text = String(String.UnicodeScalarView(cs.map(\.scalar)))
                text = text.trimmingCharacters(in: .whitespaces)
                let rect = visible.dropFirst().reduce(first.box) { $0.union($1.box) }
                return TextLine(text: text, rect: rect, baseline: first.origin.y, size: mostCommon(visible.map(\.size)))
            }
            // A line's letters step down (or up) the screen instead of across it.
            let sideways = lineOrder.contains { lineID in
                let visible = (byLine[lineID] ?? []).filter { !$0.scalar.properties.isWhitespace }
                guard let first = visible.first, let last = visible.last, visible.count >= 2 else { return false }
                return abs(last.origin.y - first.origin.y) > abs(last.origin.x - first.origin.x)
            }
            guard let firstLine = lines.first, let styleChar = styleChar(of: chars) else { return nil }
            let rect = lines.dropFirst().reduce(firstLine.rect) { $0.union($1.rect) }
            let match = FontMatcher.match(pdfFontName: styleChar.fontName, bold: styleChar.bold, italic: styleChar.italic,
                                          serif: styleChar.serif, mono: styleChar.mono)
            return TextBlock(page: page, rect: rect, lines: lines, fontName: match.postScriptName, exactFont: match.exact,
                             fontSize: mostCommon(lines.map(\.size)), argb: styleChar.argb, sideways: sideways)
        }
    }

    /// The letter whose font most of the block's letters share: a bullet in Wingdings or Symbol, or a bold
    /// lead-in ("Note:"), doesn't restyle the whole block when it's edited. Ties go to the first style.
    static func styleChar(of chars: [MuPDFDocument.Char]) -> MuPDFDocument.Char? {
        let visible = chars.filter { !$0.scalar.properties.isWhitespace }
        let letters = visible.filter {
            ($0.scalar.properties.isAlphabetic || $0.scalar.properties.numericType != nil) && !isSymbolFont($0.fontName)
        }
        guard !letters.isEmpty else { return visible.first }
        var counts: [String: (count: Int, char: MuPDFDocument.Char)] = [:]
        var order: [String] = []
        for c in letters {
            let key = "\(c.fontName)|\(c.bold)|\(c.italic)"
            if counts[key] == nil {
                order.append(key)
                counts[key] = (0, c)
            }
            counts[key]?.count += 1
        }
        return order.max { (counts[$0]?.count ?? 0) < (counts[$1]?.count ?? 0) }.flatMap { counts[$0]?.char }
    }

    /// Fonts of pictures, not letters (bullets, ticks, arrows).
    static func isSymbolFont(_ name: String) -> Bool {
        let n = name.lowercased()
        return ["wingdings", "webdings", "dingbat", "symbol", "marlett"].contains { n.contains($0) }
    }

    private static func mostCommon(_ sizes: [CGFloat]) -> CGFloat {
        var counts: [CGFloat: Int] = [:]
        for s in sizes { counts[(s * 10).rounded() / 10, default: 0] += 1 }
        return counts.max { $0.value < $1.value || ($0.value == $1.value && $0.key < $1.key) }?.key ?? 12
    }

    // MARK: laying out new text

    struct Laid: Equatable, Sendable {
        /// Display space: where the new text goes (the block's box, grown downward if needed).
        var rect: CGRect
        var fontSize: CGFloat
        var lineHeight: CGFloat
        var firstBaselineOffset: CGFloat
        /// Each drawn line and its x offset from `rect.minX`.
        var lines: [(text: String, x: CGFloat)]
        /// Each drawn line's baseline, as an offset down from `rect.minY`.
        var baselines: [CGFloat]
        var shrunk: Bool
        var grew: Bool

        static func == (a: Laid, b: Laid) -> Bool {
            a.rect == b.rect && a.fontSize == b.fontSize && a.lines.map(\.text) == b.lines.map(\.text)
                && a.lines.map(\.x) == b.lines.map(\.x) && a.baselines == b.baselines && a.shrunk == b.shrunk && a.grew == b.grew
        }
    }

    /// Lays the edited text out in the block's place: the original line breaks are kept, a line that no
    /// longer fits wraps at the block's width, and if the text is now taller it shrinks to at most 80%
    /// of the original size, then the box grows downward.
    static func layout(_ edit: TextEdit) -> Laid {
        let block = edit.block
        let width = max(block.rect.width * 1.02, block.fontSize * 3)
        var scale: CGFloat = 1
        var attempt = lay(edit.text, block: block, scale: scale, width: width)
        let fits = { (l: Laid) in l.rect.height <= block.rect.height + block.fontSize * 0.35 }
        while !fits(attempt), scale > 0.8 + 0.001 {
            scale = max(scale - 0.02, 0.8)
            attempt = lay(edit.text, block: block, scale: scale, width: width)
        }
        attempt.shrunk = scale < 1
        attempt.grew = !fits(attempt)
        if !attempt.grew { attempt.rect.size.height = max(attempt.rect.height, block.rect.height) }
        return attempt
    }

    private static func lay(_ text: String, block: TextBlock, scale: CGFloat, width: CGFloat) -> Laid {
        let size = block.fontSize * scale
        let font = CTFontCreateWithName(block.fontName as CFString, size, nil)
        let pitch = block.lineHeight * scale
        let firstOffset = block.firstBaselineOffset * scale   // keeps the top of the text where it was
        var out: [(String, CGFloat)] = []
        var baselines: [CGFloat] = []
        // A line that was in the block keeps its own baseline (so gaps between paragraphs stay), moved down by
        // one line for every line wrapped in above it; wrapped and added lines follow at the line pitch.
        var shift: CGFloat = 0
        // The line before: where its first row went, and whether it stayed one row.
        var previous: (row: CGFloat, oneRow: Bool)?
        for (i, para) in text.components(separatedBy: "\n").enumerated() {
            let indent = i < block.lines.count ? max(block.lines[i].rect.minX - block.rect.minX, 0) : 0
            let parts = wrap(para, font: font, width: width - indent)
            // A piece of the same visual line as the one before (a value after its label, text after its bullet)
            // stays on that row, at its own x, unless the piece before wrapped onto more rows.
            let sameRow = i > 0 && i < block.lines.count
                && abs(block.lines[i].baseline - block.lines[i - 1].baseline) < block.fontSize * 0.3
            for (j, part) in parts.enumerated() {
                var y = baselines.max().map { $0 + pitch } ?? firstOffset
                if j == 0, sameRow, let previous, previous.oneRow {
                    y = previous.row
                } else if j == 0, i < block.lines.count {
                    let own = (block.lines[i].baseline - block.rect.minY) * scale + shift
                    if baselines.max().map({ own >= $0 + pitch * 0.5 }) ?? true { y = own } else { shift += y - own }
                } else if j > 0 {
                    shift += pitch
                }
                if j == 0 { previous = (y, parts.count == 1) }
                out.append((part, j == 0 ? indent : 0))
                baselines.append(y)
            }
        }
        if out.isEmpty { out = [("", 0)]; baselines = [firstOffset] }
        let descent = CTFontGetDescent(font)
        let height = (baselines.max() ?? firstOffset) + descent
        let rect = CGRect(x: block.rect.minX, y: block.rect.minY, width: width, height: max(height, size))
        return Laid(rect: rect, fontSize: size, lineHeight: pitch, firstBaselineOffset: firstOffset,
                    lines: out, baselines: baselines, shrunk: false, grew: false)
    }

    private static func wrap(_ text: String, font: CTFont, width: CGFloat) -> [String] {
        guard !text.isEmpty else { return [""] }
        let attributed = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        let ns = text as NSString
        var lines: [String] = []
        var start = 0
        while start < ns.length {
            let count = CTTypesetterSuggestLineBreak(typesetter, start, Double(width))
            guard count > 0 else { break }
            lines.append(ns.substring(with: NSRange(location: start, length: count)).trimmingCharacters(in: .whitespaces))
            start += count
        }
        return lines.isEmpty ? [text] : lines
    }

    /// Draws laid-out text into a stamp `(0, 0, laid.rect.size)`, y up.
    static func draw(_ laid: Laid, fontName: String, color: CGColor, in ctx: CGContext) {
        let font = CTFontCreateWithName(fontName as CFString, laid.fontSize, nil)
        ctx.saveGState()
        ctx.textMatrix = .identity
        for (i, line) in laid.lines.enumerated() where !line.text.isEmpty {
            let ct = CTLineCreateWithAttributedString(NSAttributedString(string: line.text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ]))
            let baseline = i < laid.baselines.count ? laid.baselines[i] : laid.firstBaselineOffset + CGFloat(i) * laid.lineHeight
            ctx.textPosition = CGPoint(x: line.x, y: laid.rect.height - baseline)
            CTLineDraw(ct, ctx)
        }
        ctx.restoreGState()
    }
}
