import Foundation

/// Finds and replaces words inside a text block's text. Matches on the text itself, not on character
/// offsets from PDFKit, since PDFKit's and MuPDF's text differ slightly: ligatures ("ﬁ" reads as "fi")
/// and line breaks (a newline reads as a space).
enum FindReplace {
    static let ligatures: [Character: String] = [
        "ﬀ": "ff", "ﬁ": "fi", "ﬂ": "fl", "ﬃ": "ffi", "ﬄ": "ffl", "ﬅ": "st", "ﬆ": "st",
    ]

    /// `text` with ligatures expanded: each expanded letter (`raw`, as written; `norm`, compared) and the
    /// original character it came from (`back`).
    private struct Expanded {
        var raw: [Character] = []
        var norm: [Character] = []
        var back: [Int] = []
    }

    private static func expand(_ original: [Character], caseSensitive: Bool) -> Expanded {
        var x = Expanded()
        for (i, c) in original.enumerated() {
            var expanded: String = ligatures[c] ?? (c.isNewline ? " " : String(c))
            if !caseSensitive, let folded = sharpS[c] { expanded = folded }
            for e in expanded {
                x.raw.append(e)
                x.norm.append(caseSensitive ? e : Character(e.lowercased()))
                x.back.append(i)
            }
        }
        return x
    }

    /// Every match as a range of expanded letters, in order, never overlapping.
    private static func hits(of query: String, in x: Expanded) -> [Range<Int>] {
        let q = Array(query).map { $0.isNewline ? " " : $0 }
        guard !q.isEmpty, q.count <= x.norm.count else { return [] }
        var found: [Range<Int>] = []
        var i = 0
        while i + q.count <= x.norm.count {
            if Array(x.norm[i..<(i + q.count)]) == q {
                found.append(i..<(i + q.count))
                i += q.count
            } else {
                i += 1
            }
        }
        return found
    }

    private static func hits(of query: String, in text: String, caseSensitive: Bool) -> (Expanded, [Range<Int>]) {
        let x = expand(Array(text), caseSensitive: caseSensitive)
        let folded = caseSensitive ? query : String(query.lowercased().flatMap { sharpS[$0] ?? String($0) })
        return (x, hits(of: folded, in: x))
    }

    /// Ignoring case, "ß" is "ss", as it is to PDFKit's Find (full case folding): "strasse" finds "Straße".
    private static let sharpS: [Character: String] = ["ß": "ss", "ẞ": "ss"]

    /// Ranges (in `text`'s characters) of every match, in order. A match inside a ligature covers the
    /// whole ligature, so two matches in one ligature ("f" twice in "ﬀ") have the same range.
    static func matches(of query: String, in text: String, caseSensitive: Bool) -> [Range<Int>] {
        let (x, found) = hits(of: query, in: text, caseSensitive: caseSensitive)
        return found.map { x.back[$0.lowerBound]..<(x.back[$0.upperBound - 1] + 1) }
    }

    /// `original` with `replaced` (ranges of expanded letters) swapped for `replacement`. Characters no
    /// match touches stay as they are; a ligature a match only partly covers keeps its other letters,
    /// spelled out, on either side of the replacement. Also returns where each replacement landed.
    private static func rebuild(_ original: [Character], _ x: Expanded, replacing replaced: [Range<Int>],
                                with replacement: String) -> (text: String, inserted: [Range<Int>]) {
        var covered = [Bool](repeating: false, count: x.norm.count)
        var starts = Set<Int>()
        for r in replaced {
            starts.insert(r.lowerBound)
            for j in r { covered[j] = true }
        }
        let new = Array(replacement)
        var out: [Character] = []
        var inserted: [Range<Int>] = []
        var j = 0
        for (i, c) in original.enumerated() {
            let s = j
            while j < x.back.count, x.back[j] == i { j += 1 }
            guard covered[s..<j].contains(true) else { out.append(c); continue }
            for k in s..<j {
                if starts.contains(k) {
                    inserted.append(out.count..<(out.count + new.count))
                    out.append(contentsOf: new)
                }
                if !covered[k] { out.append(x.raw[k]) }
            }
        }
        return (String(out), inserted)
    }

    /// `text` with its `occurrence`-th match (0-based) replaced, and where the replacement landed (in the
    /// new text's characters); nil when there's no such match.
    static func replacing(_ query: String, with replacement: String, in text: String, occurrence: Int,
                          caseSensitive: Bool) -> (text: String, inserted: Range<Int>)? {
        let (x, found) = hits(of: query, in: text, caseSensitive: caseSensitive)
        guard found.indices.contains(occurrence) else { return nil }
        let r = rebuild(Array(text), x, replacing: [found[occurrence]], with: replacement)
        return r.inserted.first.map { (r.text, $0) }
    }

    /// `text` with its `occurrence`-th match (0-based) replaced, or nil when there's no such match.
    static func replace(_ query: String, with replacement: String, in text: String, occurrence: Int,
                        caseSensitive: Bool) -> String? {
        replacing(query, with: replacement, in: text, occurrence: occurrence, caseSensitive: caseSensitive)?.text
    }

    /// `text` with every match replaced, and how many there were.
    static func replaceAll(_ query: String, with replacement: String, in text: String,
                           caseSensitive: Bool) -> (text: String, count: Int) {
        let (x, found) = hits(of: query, in: text, caseSensitive: caseSensitive)
        guard !found.isEmpty else { return (text, 0) }
        return (rebuild(Array(text), x, replacing: found, with: replacement).text, found.count)
    }
}
