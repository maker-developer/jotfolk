import Foundation
import Testing
@testable import JotfolkCore

struct ReminderTimeTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func roundTripsItsStoredForm() {
        let time = ReminderTime(hour: 7, minute: 5)
        #expect(time.string == "07:05")
        #expect(ReminderTime(string: "07:05") == time)
        #expect(ReminderTime(string: "23:59") == ReminderTime(hour: 23, minute: 59))
    }

    @Test func rejectsMalformedText() {
        for text in ["", "24:00", "12:60", "9", "aa:bb", "1:2:3", "-1:00"] {
            #expect(ReminderTime(string: text) == nil, "\(text)")
        }
    }

    @Test func encodesAsItsStoredForm() throws {
        let data = try JSONEncoder().encode(["remind": ReminderTime(hour: 18, minute: 30)])
        #expect(String(decoding: data, as: UTF8.self) == #"{"remind":"18:30"}"#)
    }

    @Test func fallsOnItsDayInTheLocalTimeZone() {
        let fire = ReminderTime(hour: 9).date(on: DueDay(year: 2026, month: 12, day: 14), calendar: calendar)
        #expect(fire == date(2026, 12, 14, 9, 0))
    }

    @Test func movesOutOfTheDaylightSavingGap() {
        // Clocks in New York jump from 2:00 to 3:00 on 8 March 2026.
        let fire = ReminderTime(hour: 2, minute: 30).date(on: DueDay(year: 2026, month: 3, day: 8), calendar: calendar)
        #expect(DueDay(fire, calendar: calendar) == DueDay(year: 2026, month: 3, day: 8))
        #expect(ReminderTime(fire, calendar: calendar).hour == 3)
    }

    @Test func soonRoundsUpToTheNextStep() {
        let result = ReminderTime.soon(after: date(2026, 12, 12, 10, 21), calendar: calendar)
        #expect(result.day == DueDay(year: 2026, month: 12, day: 12))
        #expect(result.time == ReminderTime(hour: 10, minute: 25))

        let exact = ReminderTime.soon(after: date(2026, 12, 12, 10, 22), calendar: calendar)
        #expect(exact.time == ReminderTime(hour: 10, minute: 25))
    }

    @Test func soonRollsOverMidnight() {
        let result = ReminderTime.soon(after: date(2026, 12, 31, 23, 58), calendar: calendar)
        #expect(result.day == DueDay(year: 2027, month: 1, day: 1))
        #expect(result.time.hour == 0)
        #expect(result.time.minute == 5)

        let edge = ReminderTime.soon(after: date(2026, 12, 12, 23, 55), calendar: calendar)
        #expect(edge.day == DueDay(year: 2026, month: 12, day: 13))
        #expect(edge.time == ReminderTime(hour: 0, minute: 0))
    }

    @Test func planKeepsOpenFutureRemindersSoonestFirst() {
        let now = date(2026, 12, 12, 12, 0)
        let today = DueDay(year: 2026, month: 12, day: 12)
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let entries = [
            ReminderPlan.Entry(id: a, due: today.adding(days: 1, calendar: calendar), time: .morning, isDone: false),
            ReminderPlan.Entry(id: b, due: today, time: .morning, isDone: false),   // already passed
            ReminderPlan.Entry(id: c, due: today, time: .evening, isDone: false),
            ReminderPlan.Entry(id: d, due: today, time: .evening, isDone: true),    // done
        ]
        let alarms = ReminderPlan.upcoming(entries, now: now, calendar: calendar)
        #expect(alarms.map(\.id) == [c, a])
        #expect(ReminderPlan.upcoming(entries, now: now, limit: 1, calendar: calendar).map(\.id) == [c])
    }
}
