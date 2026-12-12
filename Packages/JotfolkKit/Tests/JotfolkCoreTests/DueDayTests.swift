import Foundation
import Testing
@testable import JotfolkCore

struct DueDayTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    @Test func roundTripsItsStoredForm() {
        let day = DueDay(year: 2026, month: 3, day: 7)
        #expect(day.string == "2026-03-07")
        #expect(DueDay(string: "2026-03-07") == day)
    }

    @Test func rejectsMalformedText() {
        for text in ["", "2026-13-01", "2026-00-10", "2026-01-32", "2026-01", "abc", "2026-1-1-1"] {
            #expect(DueDay(string: text) == nil, "\(text)")
        }
    }

    @Test func ordersByCalendarDay() {
        let days = ["2027-01-01", "2026-12-31", "2026-02-10", "2026-12-01"].compactMap(DueDay.init(string:))
        #expect(days.sorted().map(\.string) == ["2026-02-10", "2026-12-01", "2026-12-31", "2027-01-01"])
    }

    @Test func addsDaysAcrossMonthAndYear() {
        let day = DueDay(year: 2026, month: 12, day: 30)
        #expect(day.adding(days: 3, calendar: calendar).string == "2027-01-02")
        #expect(day.adding(days: -30, calendar: calendar).string == "2026-11-30")
    }

    @Test func countsDaysAcrossDaylightSaving() {
        // Clocks change in New York on 8 March 2026.
        let before = DueDay(year: 2026, month: 3, day: 7)
        let after = DueDay(year: 2026, month: 3, day: 9)
        #expect(before.days(to: after, calendar: calendar) == 2)
        #expect(after.days(to: before, calendar: calendar) == -2)
    }

    @Test func codesAsPlainString() throws {
        let data = try JSONEncoder().encode(["due": DueDay(year: 2026, month: 12, day: 12)])
        #expect(String(decoding: data, as: UTF8.self) == #"{"due":"2026-12-12"}"#)
        let decoded = try JSONDecoder().decode([String: DueDay].self, from: data)
        #expect(decoded["due"] == DueDay(year: 2026, month: 12, day: 12))
    }

    @Test func sortsTasksIntoSections() {
        let today = DueDay(year: 2026, month: 12, day: 12)
        let section = { (offset: Int) in DueSection(due: today.adding(days: offset, calendar: calendar), today: today, calendar: calendar) }
        #expect(section(-1) == .overdue)
        #expect(section(0) == .today)
        #expect(section(1) == .tomorrow)
        #expect(section(2) == .nextDays)
        #expect(section(7) == .nextDays)
        #expect(section(8) == .later)
    }
}
