import Foundation
import Testing
@testable import JotfolkCore

struct TimelineTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func day(_ offset: Int, hour: Int = 0) -> Date {
        Date(timeIntervalSince1970: 1_781_654_400 + Double(offset) * 86_400 + Double(hour) * 3_600)
    }

    @Test func spansWholeDays() throws {
        let span = try #require(TimelineSpan(start: day(0, hour: 15), end: day(3, hour: 9), calendar: calendar))
        #expect(span.start == day(0))
        #expect(span.end == day(3))
        #expect(span.days(calendar: calendar) == 4)
        #expect(span.offset(from: day(-2, hour: 20), calendar: calendar) == 2)
        #expect(TimelineSpan(start: nil, end: day(1), calendar: calendar) == nil)
        // An end before the start is a single day.
        #expect(TimelineSpan(start: day(2), end: day(0), calendar: calendar)?.days(calendar: calendar) == 1)
    }

    @Test func movesAndResizes() throws {
        let span = try #require(TimelineSpan(start: day(0), end: day(2), calendar: calendar))
        let moved = span.moved(by: 5, calendar: calendar)
        #expect(moved.start == day(5) && moved.end == day(7))
        #expect(span.resized(by: 3, calendar: calendar).end == day(5))
        #expect(span.resized(by: -9, calendar: calendar).end == day(0))
    }

    @Test func windowCoversRowsAndToday() throws {
        let early = try #require(TimelineSpan(start: day(-30), end: day(-28), calendar: calendar))
        let window = TimelineSpan.window(for: [early], today: day(0, hour: 10), calendar: calendar)
        #expect(window.start == day(-44))
        #expect(window.days == 105)
    }

    @Test func rangesDisplayBothEnds() {
        let value = CellValue(date: day(0), dateEnd: day(2))
        #expect(value.display(for: .date).contains("→"))
        #expect(!CellValue(date: day(0)).display(for: .date).contains("→"))
    }
}
