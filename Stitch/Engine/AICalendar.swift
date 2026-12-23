import Foundation

/// Key dates from an Ask AI answer, as all-day events in an .ics file that Calendar imports. Found on this Mac
/// with Foundation's date detector, line by line; only dates written with a year count, since "the 1st of each
/// month" or "Friday" would land on a guessed day.
nonisolated enum AICalendar {
    struct Event: Equatable, Sendable {
        /// Year, month and day.
        let day: DateComponents
        let title: String
        /// The page the answer cites for it, if any.
        let page: Int?
    }

    static func events(in answer: String) -> [Event] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return [] }
        let citation = try? NSRegularExpression(pattern: #"\s*\((?:p|pp)\.\s*([0-9]+)[^)]*\)"#)
        let year = try? NSRegularExpression(pattern: #"\b[0-9]{4}\b"#)
        var events: [Event] = []
        for raw in answer.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            for bullet in ["- ", "* ", "• "] where line.hasPrefix(bullet) {
                line = String(line.dropFirst(bullet.count)).trimmingCharacters(in: .whitespaces)
            }
            // The page it cites, then the line without citations.
            var page: Int?
            if let citation {
                let ns = line as NSString
                if let first = citation.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                   first.numberOfRanges > 1 {
                    page = Int(ns.substring(with: first.range(at: 1)))
                }
                line = citation.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: ns.length),
                                                         withTemplate: "")
            }
            let ns = line as NSString
            let whole = NSRange(location: 0, length: ns.length)
            guard let match = detector.firstMatch(in: line, range: whole), let date = match.date else { continue }
            let written = ns.substring(with: match.range)
            guard let year, year.firstMatch(in: written, range: NSRange(location: 0, length: (written as NSString).length)) != nil
            else { continue }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = match.timeZone ?? .current
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            // "March 1, 2027: the lease starts" → "The lease starts"; a date inside a sentence keeps the sentence.
            var title = line
            if match.range.location == 0 {
                let rest = ns.substring(from: match.range.upperBound)
                    .trimmingCharacters(in: CharacterSet(charactersIn: ":–—-,").union(.whitespaces))
                if rest.contains(where: \.isLetter) { title = rest }
            }
            title = title.trimmingCharacters(in: .whitespaces)
            while let last = title.last, ".;,".contains(last) { title.removeLast() }
            if let first = title.first { title = first.uppercased() + title.dropFirst() }
            events.append(Event(day: DateComponents(year: parts.year, month: parts.month, day: parts.day),
                                title: title, page: page))
        }
        return events
    }

    /// An iCalendar file of all-day events, each noting the document and page it came from.
    static func ics(_ events: [Event], document: String, stamp: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let stampText = Self.stamp(stamp)
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Stitch//Ask AI//EN", "CALSCALE:GREGORIAN"]
        for event in events {
            guard let start = calendar.date(from: event.day),
                  let end = calendar.date(byAdding: .day, value: 1, to: start) else { continue }
            let page = event.page.map { ", page \($0)" } ?? ""
            lines += [
                "BEGIN:VEVENT",
                "UID:\(UUID().uuidString)@stitch.local",
                "DTSTAMP:\(stampText)",
                "DTSTART;VALUE=DATE:\(Self.day(start, calendar))",
                "DTEND;VALUE=DATE:\(Self.day(end, calendar))",
                "SUMMARY:\(escaped(event.title))",
                "DESCRIPTION:\(escaped("From “\(document)”\(page). Found by Ask AI in Stitch: check the PDF."))",
                "TRANSP:TRANSPARENT",
                "END:VEVENT",
            ]
        }
        lines.append("END:VCALENDAR")
        return lines.map(folded).joined(separator: "\r\n") + "\r\n"
    }

    private static func day(_ date: Date, _ calendar: Calendar) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    private static func stamp(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let p = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02dT%02d%02d%02dZ", p.year ?? 0, p.month ?? 0, p.day ?? 0,
                      p.hour ?? 0, p.minute ?? 0, p.second ?? 0)
    }

    /// TEXT values: backslash, semicolon, comma and line breaks escaped.
    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
    }

    /// Lines longer than 75 octets continue on the next line after a space, never inside a character.
    private static func folded(_ line: String) -> String {
        var out: [String] = []
        var current = ""
        var limit = 75
        for character in line {
            if current.utf8.count + String(character).utf8.count > limit {
                out.append(current)
                current = ""
                limit = 74   // the leading space takes one
            }
            current.append(character)
        }
        out.append(current)
        return out.enumerated().map { $0.offset == 0 ? $0.element : " " + $0.element }.joined(separator: "\r\n")
    }
}
