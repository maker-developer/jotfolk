import Foundation
import Testing
@testable import JotfolkCore

struct GroupingTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// Wednesday 17 June 2026, 15:00 UTC.
    private let wednesday = Date(timeIntervalSince1970: 1_781_708_400)

    @Test func bucketsDates() {
        let monday = Date(timeIntervalSince1970: 1_781_481_600)
        #expect(DateGrouping.week.start(of: wednesday, calendar: calendar) == monday)
        #expect(DateGrouping.day.start(of: wednesday, calendar: calendar) == Date(timeIntervalSince1970: 1_781_654_400))
        #expect(DateGrouping.month.start(of: wednesday, calendar: calendar) == Date(timeIntervalSince1970: 1_780_272_000))
    }

    @Test func keysAndOrdersGroups() {
        let todo = PropertyOption(id: "t", name: "Pendiente", color: .gray)
        let done = PropertyOption(id: "d", name: "Hecho", color: .green)
        #expect(DatabaseGrouping.key(of: CellValue(optionIDs: ["d"]), type: .status, dates: .week) == .option("d"))
        #expect(DatabaseGrouping.key(of: CellValue(), type: .select, dates: .week) == .none)
        #expect(DatabaseGrouping.key(of: CellValue(bool: true), type: .checkbox, dates: .week) == .checked(true))
        #expect(DatabaseGrouping.ordered([.option("d")], type: .status, options: [todo, done]) == [.option("t"), .option("d")])
        #expect(DatabaseGrouping.ordered([.none, .option("t")], type: .status, options: [todo, done]).first == GroupKey.none)
        let later = Date(timeIntervalSince1970: 1_790_000_000)
        #expect(DatabaseGrouping.ordered([.date(later), .none, .date(wednesday)], type: .date, options: [])
            == [.date(wednesday), .date(later), .none])
        #expect(!DatabaseGrouping.canGroup(by: .text))
    }

    @Test func remembersCalculations() {
        var config = ViewConfig()
        let column = UUID()
        config.setCalculation(.sum, for: column)
        #expect(config.calculation(for: column) == .sum)
        let decoded = ViewConfig.decode(config.encoded())
        #expect(decoded.calculation(for: column) == .sum)
        config.forget(column)
        #expect(config.calculations == nil)
        // Settings saved before calculations existed still read.
        #expect(ViewConfig.decode(Data("{}".utf8)).calculations == nil)
    }
}
