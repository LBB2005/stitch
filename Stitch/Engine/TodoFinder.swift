import CoreGraphics
import Foundation

/// Something left to do in a document: a spot to sign, initial or date, or an empty form field.
struct TodoItem: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable { case signature, initials, date, field }

    var kind: Kind
    var page: Int
    /// PDF user space of the page.
    var rect: CGRect
    var label: String
    var done: Bool
    /// The form field, for `field` items and signature fields.
    var fieldName: String?

    var id: String {
        "\(kind.rawValue)-\(page)-\(positionKey(rect.minX))-\(positionKey(rect.minY))-\(fieldName ?? "")"
    }

    var isSigning: Bool { kind != .field }
}

/// A position as a whole number for an id. A field can be placed anywhere, even 1e20 points off the page, and
/// `Int(_:)` traps for a value that doesn't fit, so those are written out as they are.
func positionKey(_ value: CGFloat) -> String {
    guard value.isFinite, abs(value) < 1e9 else { return "\(value)" }
    return "\(Int(value.rounded()))"
}

/// Finds the to-dos on a document's pages. Conservative on purpose: a spot is a signature, initials or
/// date label next to a run of underscores, or directly under or beside a blank stretch; plus PDF
/// signature fields and empty text fields. A miss only makes the list shorter, never changes the PDF.
enum TodoFinder {
    /// A line of text on the page, in user space (`find` turns it upright using the page's rotation).
    struct Line: Sendable, Equatable {
        var text: String
        var rect: CGRect
    }

    struct Widget: Sendable, Equatable {
        enum Kind: Sendable { case text, signature, other }
        var name: String
        var label: String
        var rect: CGRect
        var kind: Kind
        var value: String
    }

    /// Something placed on a page (an overlay), in user space.
    struct Mark: Sendable, Equatable {
        enum Kind: Sendable { case signature, initials, text }
        var kind: Kind
        var page: Int
        var rect: CGRect
    }

    struct Page: Sendable, Equatable {
        var index: Int
        var bounds: CGRect
        var lines: [Line]
        var widgets: [Widget]
        /// The page's rotation as shown (PDFKit's `rotation`). Spots are found in the upright frame, where
        /// text runs along +x and "above" is +y, and handed back in user space.
        var rotation: Int = 0

        /// Upright frame (y up, origin at the shown page's bottom-left) → user space.
        var uprightToUser: CGAffineTransform {
            PageGeometry.normalized(rotation) == 0 ? .identity : PageGeometry.uprightTransform(for: bounds, rotation: rotation)
        }

        /// This page as shown: its bounds, lines and fields in the upright frame.
        var upright: Page {
            guard PageGeometry.normalized(rotation) != 0 else { return self }
            let t = uprightToUser.inverted()
            return Page(index: index, bounds: CGRect(origin: .zero, size: PageGeometry.uprightSize(of: bounds, rotation: rotation)),
                        lines: lines.map { Line(text: $0.text, rect: $0.rect.applying(t)) },
                        widgets: widgets.map { var w = $0; w.rect = w.rect.applying(t); return w })
        }
    }

    /// How close (pt) a placed item has to be to count as filling a spot.
    static let reach: CGFloat = 12

    static func find(pages: [Page], marks: [Mark]) -> [TodoItem] {
        var items: [TodoItem] = []
        /// Each item's rect as shown, for the reading order.
        var shown: [CGRect] = []
        for userPage in pages {
            let page = userPage.upright
            var spots: [TodoItem] = []
            for line in page.lines { spots += labelSpots(line, on: page) }
            // Dates only count beside a signature or initials spot, so "Date of birth" isn't one.
            spots = spots.filter { spot in
                spot.kind != .date || spots.contains { $0.kind != .date && abs($0.rect.minY - spot.rect.minY) < 16 }
            }
            // A signature field already covers its label.
            spots.removeAll { spot in page.widgets.contains { $0.kind != .other && $0.rect.intersects(spot.rect) } }
            var unique: [TodoItem] = []
            for spot in spots where !unique.contains(where: { $0.kind == spot.kind && $0.rect.intersects(spot.rect) }) {
                unique.append(spot)
            }
            for w in page.widgets {
                switch w.kind {
                case .signature:
                    unique.append(TodoItem(kind: .signature, page: page.index, rect: w.rect,
                                           label: w.label.isEmpty ? "Signature" : w.label, done: !w.value.isEmpty, fieldName: w.name))
                case .text:
                    unique.append(TodoItem(kind: .field, page: page.index, rect: w.rect, label: w.label.isEmpty ? w.name : w.label,
                                           done: !w.value.trimmingCharacters(in: .whitespaces).isEmpty, fieldName: w.name))
                case .other:
                    break
                }
            }
            let toUser = userPage.uprightToUser
            for var item in unique {
                shown.append(item.rect)
                item.rect = item.rect.applying(toUser)
                items.append(item)
            }
        }
        for i in items.indices where items[i].kind != .field && !items[i].done {
            let want: Mark.Kind = switch items[i].kind {
            case .signature: .signature
            case .initials: .initials
            default: .text
            }
            let near = items[i].rect.insetBy(dx: -reach, dy: -reach)
            items[i].done = marks.contains { $0.page == items[i].page && $0.kind == want && $0.rect.intersects(near) }
        }
        return zip(items, shown).sorted { a, b in
            if a.0.page != b.0.page { return a.0.page < b.0.page }
            if abs(a.1.maxY - b.1.maxY) > 4 { return a.1.maxY > b.1.maxY }
            return a.1.minX < b.1.minX
        }.map(\.0)
    }

    /// The spots Initial All stamps: open initials spots that aren't another person's ("Landlord initials",
    /// "Witness initials"), the same people Fill My Info leaves alone.
    static func initialAllSpots(_ items: [TodoItem]) -> [TodoItem] {
        items.filter { item in
            let label = item.label.lowercased()
            return item.kind == .initials && !item.done && !AutoFill.otherPeople.contains(where: label.contains)
        }
    }

    // MARK: labels

    static func kind(ofLabel raw: String) -> TodoItem.Kind? {
        let s = raw.replacingOccurrences(of: "_", with: " ").lowercased()
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ":.-()[]*")))
        guard !s.isEmpty, s.count <= 40 else { return nil }
        let words = s.split(whereSeparator: { !$0.isLetter }).map(String.init)
        // "Signature date", "Date signed": a date, whatever else the label says.
        if words.contains("date"), s.count <= 24, words.last == "date" || words.first == "date" { return .date }
        // "Initials", "Tenant initials", "Initial here", "Please initial"; not "Initial deposit" or "Initial term".
        if words.contains("initials") || words.last == "initial" || s.hasPrefix("initial here") { return .initials }
        // "Signed", "Signed by"; not "Signed this ___ day of" or "Signed on" (a date) or "Signed at" (a place).
        let signedLabel = words.first == "signed"
            && (words.count == 1 || !["this", "on", "at", "in", "and", "the", "of", "as", "sealed"].contains(words[1]))
        if s.contains("signature") || s.contains("sign here") || s == "sign" || signedLabel { return .signature }
        if words.contains("date"), s.count <= 24 { return .date }
        return nil
    }

    /// The words a blank belongs to: what follows the last sentence break before it ("…per month. Sign here:"
    /// → "Sign here:"), so a long sentence ahead of a label neither hides the spot nor becomes its name.
    static func lastClause(_ s: String) -> String {
        let chars = Array(s)
        var cut = 0
        for i in chars.indices.dropLast() where ".!?;".contains(chars[i]) && chars[i + 1] == " " { cut = i + 2 }
        return String(chars[cut...])
    }

    private static func cleanLabel(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ":.-*")))
        guard let first = t.first else { return t }
        return first.uppercased() + t.dropFirst()
    }

    /// Spots from one line: each "label ____" pair, or a lone label with a blank stretch above or beside.
    private static func labelSpots(_ line: Line, on page: Page) -> [TodoItem] {
        let chars = Array(line.text)
        guard !chars.isEmpty, line.rect.width > 0 else { return [] }
        let charWidth = line.rect.width / CGFloat(chars.count)
        // Runs of 3+ underscores.
        var runs: [Range<Int>] = []
        var i = 0
        while i < chars.count {
            if chars[i] == "_" {
                var j = i
                while j < chars.count, chars[j] == "_" { j += 1 }
                if j - i >= 3 { runs.append(i..<j) }
                i = j
            } else { i += 1 }
        }
        var spots: [TodoItem] = []
        if !runs.isEmpty {
            var labelStart = 0
            for (n, run) in runs.enumerated() {
                let before = lastClause(String(chars[labelStart..<run.lowerBound]))
                // "Signature ______" or "______ (Signature)" with the label after the last run.
                var label = before
                if kind(ofLabel: label) == nil, n == runs.count - 1 {
                    label = String(chars[run.upperBound...])
                }
                labelStart = run.upperBound
                guard let kind = kind(ofLabel: label) else { continue }
                let x0 = line.rect.minX + CGFloat(run.lowerBound) * charWidth
                let x1 = line.rect.minX + CGFloat(run.upperBound) * charWidth
                let height = kind == .initials ? 22.0 : 28.0
                let rect = CGRect(x: x0, y: line.rect.minY, width: x1 - x0, height: max(height, line.rect.height))
                spots.append(TodoItem(kind: kind, page: page.index, rect: rect, label: cleanLabel(label), done: false))
            }
            return spots
        }
        let label = lastClause(line.text)
        guard let kind = kind(ofLabel: label) else { return [] }
        let others = page.lines.filter { $0 != line }
        func blank(_ r: CGRect) -> Bool {
            page.bounds.insetBy(dx: -1, dy: -1).contains(r) && !others.contains { $0.rect.intersects(r) }
        }
        let width = max(line.rect.width, kind == .initials ? 60 : kind == .date ? 110 : 150)
        let height: CGFloat = kind == .initials ? 22 : 28
        let above = CGRect(x: line.rect.minX, y: line.rect.maxY + 1, width: width, height: height)
        let besideWidth = min(kind == .initials ? 70 : kind == .date ? 110 : 170, page.bounds.maxX - 18 - line.rect.maxX)
        let beside = CGRect(x: line.rect.maxX + 4, y: line.rect.minY - 2, width: max(besideWidth, 0), height: height)
        let trimmed = line.text.trimmingCharacters(in: .whitespaces)
        let order = trimmed.hasSuffix(":") ? [beside, above] : [above, beside]
        guard let rect = order.first(where: { $0.width >= 30 && blank($0) }) else { return [] }
        return [TodoItem(kind: kind, page: page.index, rect: rect, label: cleanLabel(label), done: false)]
    }
}
