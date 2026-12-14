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

struct FilterMatchTests {
    private let status = UUID(), hours = UUID()

    private func filter(_ property: UUID, _ op: FilterOperator, option: String? = nil, number: Double? = nil) -> ViewFilter {
        var filter = ViewFilter(property: property, op: op)
        filter.optionID = option
        filter.number = number
        return filter
    }

    private func passes(_ config: ViewConfig, option: String, hours value: Double) -> Bool {
        config.passes(
            value: { $0 == self.status ? CellValue(optionIDs: [option]) : CellValue(number: value) },
            type: { $0 == self.status ? .some(.status) : $0 == self.hours ? .some(.number) : nil }
        )
    }

    @Test func allOrAny() {
        var config = ViewConfig()
        config.filters = [filter(status, .equals, option: "done"), filter(hours, .greaterThan, number: 5)]
        #expect(!passes(config, option: "done", hours: 3))
        config.filterMatch = .any
        #expect(passes(config, option: "done", hours: 3))
        #expect(!passes(config, option: "todo", hours: 3))
    }

    @Test func groupsCountAsOne() {
        // Hours over 5 and (done or doing).
        var config = ViewConfig()
        config.filters = [filter(hours, .greaterThan, number: 5)]
        config.filterGroups = [FilterGroup(match: .any, filters: [filter(status, .equals, option: "done"), filter(status, .equals, option: "doing")])]
        #expect(passes(config, option: "doing", hours: 8))
        #expect(!passes(config, option: "todo", hours: 8))
        #expect(!passes(config, option: "done", hours: 2))
        #expect(config.filterCount == 3)
        // A filter on a property that is gone is skipped.
        config.filters.append(filter(UUID(), .isEmpty))
        #expect(passes(config, option: "done", hours: 8))
        config.forget(status)
        #expect(config.filterGroups == nil)
    }
}
