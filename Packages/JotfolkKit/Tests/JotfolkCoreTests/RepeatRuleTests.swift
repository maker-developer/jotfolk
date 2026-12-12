import Foundation
import Testing
@testable import JotfolkCore

struct RepeatRuleTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func day(_ text: String) -> DueDay { DueDay(string: text)! }

    @Test func roundTripsItsStoredForm() {
        let rules: [RepeatRule] = [.daily, .weekdays, .weekly(weekday: 2), .monthly(day: 31)]
        for rule in rules {
            #expect(RepeatRule(string: rule.string) == rule)
        }
        #expect(RepeatRule.weekly(weekday: 2).string == "weekly-2")
    }

    @Test func rejectsMalformedText() {
        for text in ["", "hourly", "weekly", "weekly-0", "weekly-8", "monthly-32", "monthly-x", "daily-1-2"] {
            #expect(RepeatRule(string: text) == nil, "\(text)")
        }
    }

    @Test func dailyAndWeekdays() {
        // 11 Dec 2026 is a Friday.
        #expect(RepeatRule.daily.next(after: day("2026-12-11"), calendar: calendar) == day("2026-12-12"))
        #expect(RepeatRule.weekdays.next(after: day("2026-12-11"), calendar: calendar) == day("2026-12-14"))
        #expect(RepeatRule.weekdays.next(after: day("2026-12-12"), calendar: calendar) == day("2026-12-14"))
        #expect(RepeatRule.weekdays.first(onOrAfter: day("2026-12-13"), calendar: calendar) == day("2026-12-14"))
        #expect(RepeatRule.weekdays.first(onOrAfter: day("2026-12-11"), calendar: calendar) == day("2026-12-11"))
    }

    @Test func weeklyKeepsItsWeekday() {
        let rule = RepeatRule.weekly(weekday: 2).anchored(to: day("2026-12-14"), calendar: calendar)   // Monday
        #expect(rule == .weekly(weekday: 2))
        #expect(rule.next(after: day("2026-12-14"), calendar: calendar) == day("2026-12-21"))
        // Postponed to Wednesday, it still comes back on Monday.
        #expect(rule.next(after: day("2026-12-16"), calendar: calendar) == day("2026-12-21"))
        #expect(rule.next(after: day("2026-12-28"), calendar: calendar) == day("2027-01-04"))
    }

    @Test func monthlyClampsToShortMonths() {
        let rule = RepeatRule.monthly(day: 31)
        #expect(rule.next(after: day("2027-01-31"), calendar: calendar) == day("2027-02-28"))
        #expect(rule.next(after: day("2027-02-28"), calendar: calendar) == day("2027-03-31"))
        #expect(rule.next(after: day("2027-02-10"), calendar: calendar) == day("2027-02-28"))
        #expect(rule.next(after: day("2026-12-31"), calendar: calendar) == day("2027-01-31"))
        #expect(RepeatRule.monthly(day: 29).next(after: day("2028-01-29"), calendar: calendar) == day("2028-02-29"))
        #expect(RepeatRule.monthly(day: 1).anchored(to: day("2026-12-15")) == .monthly(day: 15))
    }

    @Test func completingSkipsDaysAlreadyOver() {
        let today = day("2026-12-12")
        // Done on time or early: the next occurrence.
        #expect(RepeatRule.daily.dueAfterCompleting(today, today: today, calendar: calendar) == day("2026-12-13"))
        #expect(RepeatRule.daily.dueAfterCompleting(day("2026-12-14"), today: today, calendar: calendar) == day("2026-12-15"))
        // Done three days late: back tomorrow, not on a day that has passed.
        #expect(RepeatRule.daily.dueAfterCompleting(day("2026-12-09"), today: today, calendar: calendar) == day("2026-12-13"))
        // A Monday task done late on Saturday comes back on the next Monday.
        #expect(RepeatRule.weekly(weekday: 2).dueAfterCompleting(day("2026-12-07"), today: today, calendar: calendar) == day("2026-12-14"))
    }

    @Test func encodesAsItsStoredForm() throws {
        let data = try JSONEncoder().encode(["repeat": RepeatRule.monthly(day: 5)])
        #expect(String(decoding: data, as: UTF8.self) == #"{"repeat":"monthly-5"}"#)
    }
}
