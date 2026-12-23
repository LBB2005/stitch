import XCTest
@testable import Stitch

/// Key dates → Calendar: each line of the answer with a date written with its year becomes an all-day event
/// (dates without a year, like "the 1st of each month" or "Friday", would land on a guessed day, so they're left
/// out). The .ics file is what Calendar imports: CRLF lines of at most 75 octets, text escaped.
final class AICalendarTests: XCTestCase {
    private let answer = """
        Here are the dates in this document, in order:

        - March 1, 2027: the lease starts (p. 1).
        - The 1st of each month: rent of $1,200 is due; a $75 late fee applies after the 5th (p. 1).
        - December 31, 2027: last day to give 60 days' written notice if you don't want it to renew (p. 2).
        - February 29, 2028: the lease ends, then renews month to month unless notice was given (pp. 2–3).
        - Rent is reviewed every Friday (p. 3).
        """

    private func day(_ y: Int, _ m: Int, _ d: Int) -> DateComponents { DateComponents(year: y, month: m, day: d) }

    func testDatesWithAYearBecomeEvents() {
        let events = AICalendar.events(in: answer)
        XCTAssertEqual(events.map(\.day), [day(2027, 3, 1), day(2027, 12, 31), day(2028, 2, 29)])
        XCTAssertEqual(events.map(\.title), ["The lease starts",
                                             "Last day to give 60 days' written notice if you don't want it to renew",
                                             "The lease ends, then renews month to month unless notice was given"])
        XCTAssertEqual(events.map(\.page), [1, 2, 2])
    }

    func testADateInsideASentenceKeepsTheSentence() {
        let events = AICalendar.events(in: "- You must move out by June 30, 2028 or pay double rent (p. 4).")
        XCTAssertEqual(events.map(\.day), [day(2028, 6, 30)])
        XCTAssertEqual(events.first?.title, "You must move out by June 30, 2028 or pay double rent")
    }

    func testNoDatesNoEvents() {
        XCTAssertTrue(AICalendar.events(in: "The document doesn't give any dates.").isEmpty)
    }

    func testTheCalendarFile() throws {
        let events = AICalendar.events(in: answer)
        let ics = AICalendar.ics(events, document: "Lease, Unit 4B; 2027", stamp: Date(timeIntervalSince1970: 0))
        XCTAssertTrue(ics.hasPrefix("BEGIN:VCALENDAR\r\nVERSION:2.0\r\n"), ics)
        XCTAssertTrue(ics.hasSuffix("END:VCALENDAR\r\n"))
        XCTAssertEqual(ics.components(separatedBy: "BEGIN:VEVENT").count - 1, 3)
        XCTAssertTrue(ics.contains("DTSTART;VALUE=DATE:20270301\r\nDTEND;VALUE=DATE:20270302\r\n"), ics)
        XCTAssertTrue(ics.contains("DTSTART;VALUE=DATE:20280229\r\nDTEND;VALUE=DATE:20280301\r\n"), "a leap day ends on March 1")
        XCTAssertTrue(ics.contains("DTSTAMP:19700101T000000Z\r\n"))
        XCTAssertTrue(ics.contains("Lease\\, Unit 4B\\; 2027"), "commas and semicolons escaped")
        XCTAssertFalse(ics.replacingOccurrences(of: "\r\n", with: "").contains("\n"), "only CRLF line ends")
        for line in ics.components(separatedBy: "\r\n") {
            XCTAssertLessThanOrEqual(line.utf8.count, 75, line)
        }
        // Unfolded, the long summary is whole again.
        let unfolded = ics.replacingOccurrences(of: "\r\n ", with: "")
        XCTAssertTrue(unfolded.contains("SUMMARY:Last day to give 60 days' written notice if you don't want it to renew"), unfolded)
    }

    func testFoldingNeverSplitsACharacter() {
        let events = [AICalendar.Event(day: day(2027, 1, 2), title: String(repeating: "é—", count: 40), page: nil)]
        let ics = AICalendar.ics(events, document: "Ünïcode", stamp: Date(timeIntervalSince1970: 0))
        for line in ics.components(separatedBy: "\r\n") {
            XCTAssertLessThanOrEqual(line.utf8.count, 75)
        }
        XCTAssertTrue(ics.replacingOccurrences(of: "\r\n ", with: "").contains(String(repeating: "é—", count: 40)))
    }
}
