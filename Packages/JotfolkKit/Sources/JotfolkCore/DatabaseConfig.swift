import Foundation

// The JSON kept in `PropertyDefinition.config` and `ViewDefinition.config`, and the pure
// filtering and sorting rules a database view applies to its rows.

/// The id that stands for a row's title (it is the page title, not a property).
public enum DatabaseField {
    public static let title = UUID(uuidString: "00000000-0000-0000-0000-00000000007E")!
}

/// The colour of a select, multi-select or status option.
public enum OptionColor: String, CaseIterable, Codable, Sendable {
    case gray, brown, orange, yellow, green, blue, purple, pink, red
}

/// One choice of a select, multi-select or status property.
public struct PropertyOption: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var color: OptionColor
    /// Status options only: whether the option means not started, in progress or done.
    public var group: StatusGroup?

    public init(id: String = UUID().uuidString, name: String, color: OptionColor, group: StatusGroup? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.group = group
    }
}

/// Settings of a property, stored as versioned JSON.
public struct PropertyConfig: Codable, Equatable, Sendable {
    public var version = 1
    public var options: [PropertyOption] = []
    /// Formula properties: what to work out, e.g. `prop("Grade") * 2`.
    public var formula: String?
    /// Relation properties: the page of the database its rows point to.
    public var relationTarget: UUID?
    /// Rollup properties: what to summarise.
    public var rollup: RollupConfig?
    /// Unique ID properties: the letters before the number ("TASK" for TASK-12).
    public var idPrefix: String?
    /// Number properties: how the numbers are drawn (`nil` = as they are).
    public var number: NumberLook?

    public init(options: [PropertyOption] = []) {
        self.options = options
    }

    public static func decode(_ data: Data) -> PropertyConfig {
        (try? JSONDecoder().decode(PropertyConfig.self, from: data)) ?? PropertyConfig()
    }

    public func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    public func option(_ id: String?) -> PropertyOption? {
        guard let id else { return nil }
        return options.first { $0.id == id }
    }

    /// A colour for the next new option, going round the palette.
    public var nextColor: OptionColor {
        let palette = OptionColor.allCases.filter { $0 != .gray }
        return palette[options.count % palette.count]
    }

    /// The options a new status property starts with.
    public static func defaultStatus(notStarted: String, inProgress: String, done: String) -> PropertyConfig {
        PropertyConfig(options: [
            PropertyOption(name: notStarted, color: .gray, group: .toDo),
            PropertyOption(name: inProgress, color: .blue, group: .inProgress),
            PropertyOption(name: done, color: .green, group: .done),
        ])
    }
}

/// What a rollup summarises: a property of the rows a relation of this database points to.
public struct RollupConfig: Codable, Equatable, Sendable {
    /// The relation property of this database.
    public var relation: UUID
    /// The property of the related rows (`DatabaseField.title` for their titles).
    public var property: UUID
    public var function: RollupFunction

    public init(relation: UUID, property: UUID, function: RollupFunction) {
        self.relation = relation
        self.property = property
        self.function = function
    }
}

/// How a rollup summarises the related rows' values.
public enum RollupFunction: String, CaseIterable, Codable, Sendable {
    case showOriginal, count, countValues, countUnique, countEmpty
    case sum, average, median, min, max, range
    case earliest, latest
    case percentChecked, percentNotChecked, percentEmpty, percentNotEmpty, percentDone

    /// The result is a share out of 100.
    public var isPercent: Bool { rawValue.hasPrefix("percent") }

    /// The summaries that make sense for the related property's type (`nil` = titles).
    public static func available(for type: PropertyType?) -> [RollupFunction] {
        let counting: [RollupFunction] = [.showOriginal, .count, .countValues, .countUnique, .countEmpty, .percentEmpty, .percentNotEmpty]
        switch type {
        case .number, .uniqueID: return counting + [.sum, .average, .median, .min, .max, .range]
        case .formula, .rollup: return counting + [.sum, .average, .median, .min, .max, .range, .earliest, .latest]
        case .date, .createdTime, .editedTime: return counting + [.earliest, .latest, .range]
        case .checkbox: return [.showOriginal, .count, .percentChecked, .percentNotChecked]
        case .status: return counting + [.percentDone]
        default: return counting
        }
    }
}

public enum Rollup {
    /// Summarises the related rows' values of a property.
    public static func compute(
        _ function: RollupFunction,
        values: [CellValue],
        type: PropertyType?,
        options: [PropertyOption] = [],
        calendar: Calendar = .current
    ) -> FormulaValue {
        let items = values.map { $0.formulaValue(for: type, options: options) }
        let filled = items.filter { !$0.isEmpty }
        let total = Double(values.count)
        func percent(_ part: Int) -> FormulaValue {
            values.isEmpty ? .empty : .number((Double(part) / total * 100).rounded())
        }
        let numbers = filled.compactMap(\.number)
        let dates = filled.compactMap(\.date)
        switch function {
        case .showOriginal:
            return .list(filled)
        case .count:
            return .number(total)
        case .countValues:
            return .number(Double(filled.count))
        case .countUnique:
            return .number(Double(Set(filled.map { $0.display() }).count))
        case .countEmpty:
            return .number(Double(items.count - filled.count))
        case .sum:
            return .number(numbers.reduce(0, +))
        case .average:
            return numbers.isEmpty ? .empty : .number(numbers.reduce(0, +) / Double(numbers.count))
        case .median:
            guard !numbers.isEmpty else { return .empty }
            let sorted = numbers.sorted()
            let middle = sorted.count / 2
            return .number(sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle])
        case .min:
            return numbers.min().map(FormulaValue.number) ?? .empty
        case .max:
            return numbers.max().map(FormulaValue.number) ?? .empty
        case .range:
            if let first = dates.min(), let last = dates.max(), numbers.isEmpty {
                let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: first), to: calendar.startOfDay(for: last)).day ?? 0
                return .number(Double(days))
            }
            guard let low = numbers.min(), let high = numbers.max() else { return .empty }
            return .number(high - low)
        case .earliest:
            return dates.min().map(FormulaValue.date) ?? .empty
        case .latest:
            return dates.max().map(FormulaValue.date) ?? .empty
        case .percentChecked:
            return percent(values.filter(\.bool).count)
        case .percentNotChecked:
            return percent(values.filter { !$0.bool }.count)
        case .percentEmpty:
            return percent(items.count - filled.count)
        case .percentNotEmpty:
            return percent(filled.count)
        case .percentDone:
            let done = Set(options.filter { $0.group == .done }.map(\.id))
            return percent(values.filter { value in value.optionIDs.contains { done.contains($0) } }.count)
        }
    }
}

/// How a chart draws its groups.
public enum ChartStyle: String, CaseIterable, Codable, Sendable {
    case bars, donut
}

extension RollupFunction {
    /// What a chart works out per group for a property of `type` (a share is averaged, not
    /// added up).
    public static func chartMeasure(for type: PropertyType, isPercent: Bool) -> RollupFunction {
        isPercent ? .average : .sum
    }
}

/// How much time a timeline shows across.
public enum TimelineScale: String, CaseIterable, Codable, Sendable {
    case week, month, quarter

    /// The width of a day, in points.
    public var dayWidth: Double {
        switch self {
        case .week: 48
        case .month: 18
        case .quarter: 7
        }
    }
}

/// Where rows sit on a timeline: whole days, start and end included.
public struct TimelineSpan: Equatable, Sendable {
    public var start: Date
    public var end: Date

    /// A row's span from its start and end dates; an end before the start, or none, makes a
    /// one-day span.
    public init?(start: Date?, end: Date?, calendar: Calendar = .current) {
        guard let start else { return nil }
        let first = calendar.startOfDay(for: start)
        let last = end.map { calendar.startOfDay(for: $0) } ?? first
        self.start = first
        self.end = max(first, last)
    }

    /// How many days the span covers, at least one.
    public func days(calendar: Calendar = .current) -> Int {
        (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1
    }

    /// Days from `origin` to the start.
    public func offset(from origin: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: origin), to: start).day ?? 0
    }

    /// The span moved by whole days, keeping its length.
    public func moved(by days: Int, calendar: Calendar = .current) -> TimelineSpan {
        var span = self
        span.start = calendar.date(byAdding: .day, value: days, to: start) ?? start
        span.end = calendar.date(byAdding: .day, value: days, to: end) ?? end
        return span
    }

    /// The span with its end moved by whole days; it never ends before it starts.
    public func resized(by days: Int, calendar: Calendar = .current) -> TimelineSpan {
        var span = self
        span.end = max(start, calendar.date(byAdding: .day, value: days, to: end) ?? end)
        return span
    }

    /// The days a timeline shows for `spans`: from a little before the earliest (or before
    /// `today`) to a little after the latest, whichever is wider.
    public static func window(for spans: [TimelineSpan], today: Date, calendar: Calendar = .current) -> (start: Date, days: Int) {
        let day = calendar.startOfDay(for: today)
        let first = min(spans.map(\.start).min() ?? day, day)
        let last = max(spans.map(\.end).max() ?? day, day)
        let start = calendar.date(byAdding: .day, value: -14, to: first) ?? first
        let end = calendar.date(byAdding: .day, value: 60, to: last) ?? last
        return (start, (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1)
    }
}

/// How wide the groups of rows grouped by a date are.
public enum DateGrouping: String, CaseIterable, Codable, Sendable {
    case day, week, month, year

    /// The first moment of the group `date` falls in.
    public func start(of date: Date, calendar: Calendar = .current) -> Date {
        let component: Calendar.Component = switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
        return calendar.dateInterval(of: component, for: date)?.start ?? calendar.startOfDay(for: date)
    }
}

/// Which group a row goes in.
public enum GroupKey: Hashable, Sendable {
    case none
    case option(String)
    case checked(Bool)
    case date(Date)
}

/// Grouping rows of a table or list by a property.
public enum DatabaseGrouping {
    /// The property types rows can be grouped by in tables and lists (boards take status and
    /// select only, and people).
    public static func canGroup(by type: PropertyType) -> Bool {
        [.status, .select, .person, .checkbox, .date, .createdTime, .editedTime].contains(type)
    }

    public static func key(of value: CellValue, type: PropertyType, dates: DateGrouping, calendar: Calendar = .current) -> GroupKey {
        switch type {
        case .checkbox: return .checked(value.bool)
        case .date, .createdTime, .editedTime: return value.date.map { .date(dates.start(of: $0, calendar: calendar)) } ?? .none
        default: return value.optionIDs.first.map(GroupKey.option) ?? .none
        }
    }

    /// The groups in the order they show: options in their order, unchecked before checked,
    /// dates oldest first; rows without a value come first for options and last for dates.
    /// Every option gets a group, even an empty one.
    public static func ordered(_ keys: Set<GroupKey>, type: PropertyType, options: [PropertyOption]) -> [GroupKey] {
        switch type {
        case .checkbox:
            return [.checked(false), .checked(true)]
        case .date, .createdTime, .editedTime:
            let dates = keys.compactMap { if case .date(let date) = $0 { date } else { nil } }.sorted()
            return dates.map(GroupKey.date) + (keys.contains(.none) ? [.none] : [])
        default:
            let known = options.map { GroupKey.option($0.id) }
            return (keys.contains(.none) ? [.none] : []) + known
        }
    }
}

/// What a filter checks.
public enum FilterOperator: String, CaseIterable, Codable, Sendable {
    case contains, doesNotContain
    case equals, notEquals
    case greaterThan, lessThan
    case before, after
    case isEmpty, isNotEmpty
    case checked, unchecked

    /// The checks that make sense for a property type (`nil` = the title).
    public static func available(for type: PropertyType?) -> [FilterOperator] {
        switch type {
        case nil, .text, .url: [.contains, .doesNotContain, .isEmpty, .isNotEmpty]
        case .number: [.equals, .greaterThan, .lessThan, .isEmpty, .isNotEmpty]
        case .select, .status: [.equals, .notEquals, .isEmpty, .isNotEmpty]
        case .multiSelect, .person: [.contains, .doesNotContain, .isEmpty, .isNotEmpty]
        case .date: [.equals, .before, .after, .isEmpty, .isNotEmpty]
        case .checkbox: [.checked, .unchecked]
        case .relation: [.isEmpty, .isNotEmpty]
        case .formula, .rollup: [.contains, .doesNotContain, .equals, .greaterThan, .lessThan, .isEmpty, .isNotEmpty, .checked, .unchecked]
        case .createdTime, .editedTime: [.equals, .before, .after]
        case .uniqueID: [.equals, .greaterThan, .lessThan]
        }
    }

    /// Whether the filter needs a value to compare with.
    public var needsValue: Bool {
        switch self {
        case .isEmpty, .isNotEmpty, .checked, .unchecked: false
        default: true
        }
    }
}

/// Whether rows must meet every condition or at least one.
public enum FilterMatch: String, CaseIterable, Codable, Sendable {
    case all, any
}

/// Conditions that count as one: "(A or B) and C".
public struct FilterGroup: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var match: FilterMatch
    public var filters: [ViewFilter]

    public init(match: FilterMatch = .any, filters: [ViewFilter] = []) {
        self.match = match
        self.filters = filters
    }
}

extension Array {
    var nilIfEmpty: Self? { isEmpty ? nil : self }
}

/// One condition of a view; a row shows when it meets all of them (or any, as the view says).
public struct ViewFilter: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var property: UUID
    public var op: FilterOperator
    public var text = ""
    public var number: Double?
    public var optionID: String?
    public var date: Date?

    public init(property: UUID, op: FilterOperator) {
        self.property = property
        self.op = op
    }
}

/// One sort of a view; later sorts break ties of earlier ones.
public struct ViewSort: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var property: UUID
    public var ascending = true

    public init(property: UUID, ascending: Bool = true) {
        self.property = property
        self.ascending = ascending
    }
}

/// Settings of a view, stored as versioned JSON.
public struct ViewConfig: Codable, Equatable, Sendable {
    public var version = 1
    public var filters: [ViewFilter] = []
    public var sorts: [ViewSort] = []
    /// Board views: the select or status property whose options are the columns.
    public var groupBy: UUID?
    /// Properties not shown in this view.
    public var hidden: [UUID] = []
    /// Calendar views: the date property that places rows on days (the first one when unset).
    public var dateProperty: UUID?
    /// Table footers: what each column adds up to, by property id (`DatabaseField.title` for
    /// the title). Missing when nothing is calculated.
    public var calculations: [String: RollupFunction]?
    /// Tables and lists grouped by a date: how wide each group is.
    public var dateGrouping: DateGrouping?
    /// Timelines: the date property where bars end (`nil` = the end of the start date's range).
    public var endProperty: UUID?
    /// Timelines: how zoomed in they are.
    public var timelineScale: TimelineScale?
    /// Whether rows meet all the filters and groups or any one of them (`nil` = all).
    public var filterMatch: FilterMatch?
    /// Filters that count as one condition, with their own all/any.
    public var filterGroups: [FilterGroup]?
    /// The template "New" starts from, when it still exists.
    public var defaultTemplate: UUID?
    /// Charts: bars or a donut (`nil` = bars).
    public var chartStyle: ChartStyle?
    /// Charts: the number each group adds up (`nil` = how many rows it has).
    public var chartValue: UUID?
    /// Forms: the note under the form's name, what it's for.
    public var formDescription: String?
    /// Forms: the question that fills the row's title ("Your name"); `nil` = "Name".
    public var formTitleQuestion: String?
    /// Forms: the questions that must be answered, by property id (`DatabaseField.title` for
    /// the title).
    public var formRequired: [UUID]?
    /// Tables: how wide each column is, by property id, when it isn't the usual width.
    public var widths: [String: Double]?
    /// The status or select property whose colours the rows take.
    public var tint: UUID?
    /// Tables: rows with room for three lines.
    public var isTall: Bool?
    /// Boards: the number each column adds up in its header.
    public var boardTotal: UUID?

    /// How many conditions the view has, groups included.
    public var filterCount: Int {
        filters.count + (filterGroups ?? []).reduce(0) { $0 + $1.filters.count }
    }

    /// Whether a row passes the view's filters. `value` reads a property of the row; `type`
    /// says what a property is (`nil` for the title or a property that is gone, whose filters
    /// are skipped).
    public func passes(value: (UUID) -> CellValue, type: (UUID) -> PropertyType??) -> Bool {
        func check(_ filter: ViewFilter) -> Bool? {
            guard let kind = type(filter.property) else { return nil }
            return filter.matches(value(filter.property), type: kind)
        }
        var results = filters.compactMap(check)
        for group in filterGroups ?? [] {
            let inner = group.filters.compactMap(check)
            guard !inner.isEmpty else { continue }
            results.append(group.match == .any ? inner.contains(true) : !inner.contains(false))
        }
        guard !results.isEmpty else { return true }
        return filterMatch == .any ? results.contains(true) : !results.contains(false)
    }

    public func calculation(for property: UUID) -> RollupFunction? {
        calculations?[property.uuidString]
    }

    public mutating func setCalculation(_ function: RollupFunction?, for property: UUID) {
        var all = calculations ?? [:]
        all[property.uuidString] = function
        calculations = all.isEmpty ? nil : all
    }

    public init() {}

    public static func decode(_ data: Data) -> ViewConfig {
        (try? JSONDecoder().decode(ViewConfig.self, from: data)) ?? ViewConfig()
    }

    public func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    /// Drops everything that points at a property that no longer exists.
    public mutating func forget(_ property: UUID) {
        filters.removeAll { $0.property == property }
        if var groups = filterGroups {
            for index in groups.indices { groups[index].filters.removeAll { $0.property == property } }
            filterGroups = groups.filter { !$0.filters.isEmpty }.nilIfEmpty
        }
        sorts.removeAll { $0.property == property }
        hidden.removeAll { $0 == property }
        if groupBy == property { groupBy = nil }
        if dateProperty == property { dateProperty = nil }
        setCalculation(nil, for: property)
        if endProperty == property { endProperty = nil }
        if chartValue == property { chartValue = nil }
        if tint == property { tint = nil }
        if boardTotal == property { boardTotal = nil }
        widths?[property.uuidString] = nil
    }
}

/// A row's value for one property, whatever its type.
public struct CellValue: Equatable, Sendable {
    public var text = ""
    public var number: Double?
    public var date: Date?
    /// Dates: where a range ends (`nil` = a single day).
    public var dateEnd: Date?
    public var bool = false
    public var optionIDs: [String] = []
    public var url = ""
    /// Relations: the rows pointed to.
    public var related: [UUID] = []
    /// Formulas and rollups: what they work out to (also copied into text, number, date and
    /// bool, so filters and sorts treat it like any value).
    public var result: FormulaValue?

    public init(
        text: String = "", number: Double? = nil, date: Date? = nil, dateEnd: Date? = nil, bool: Bool = false,
        optionIDs: [String] = [], url: String = "", related: [UUID] = [], result: FormulaValue? = nil
    ) {
        self.text = text
        self.number = number
        self.date = date
        self.dateEnd = dateEnd
        self.bool = bool
        self.optionIDs = optionIDs
        self.url = url
        self.related = related
        self.result = result
    }

    /// A worked-out value, with its words, number, date and yes/no filled in.
    public static func computed(_ result: FormulaValue, locale: Locale = .current) -> CellValue {
        var value = CellValue(text: result.display(locale: locale), result: result)
        value.number = result.isEmpty ? nil : {
            if case .text = result { return nil }
            return result.number
        }()
        value.date = result.date
        if case .bool(let bool) = result { value.bool = bool }
        return value
    }

    /// The value as a formula sees it through `prop()`.
    public func formulaValue(for type: PropertyType?, options: [PropertyOption] = []) -> FormulaValue {
        switch type {
        case nil, .text: return .text(text)
        case .url: return .text(url)
        case .number, .uniqueID: return number.map(FormulaValue.number) ?? .empty
        case .date, .createdTime, .editedTime: return date.map(FormulaValue.date) ?? .empty
        case .checkbox: return .bool(bool)
        case .select, .status:
            return optionIDs.first.flatMap { id in options.first { $0.id == id } }.map { .text($0.name) } ?? .empty
        case .multiSelect, .person:
            return .list(optionIDs.compactMap { id in options.first { $0.id == id } }.map { .text($0.name) })
        case .relation, .formula, .rollup:
            return result ?? .empty
        }
    }

    /// Whether the value is blank for a property type (`nil` = the title).
    public func isEmpty(for type: PropertyType?) -> Bool {
        switch type {
        case nil, .text: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .url: url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .number: number == nil
        case .date: date == nil
        case .checkbox: !bool
        case .select, .status, .multiSelect, .person: optionIDs.isEmpty
        case .relation: related.isEmpty
        case .formula, .rollup: (result ?? .empty).isEmpty
        case .createdTime, .editedTime: date == nil
        case .uniqueID: number == nil
        }
    }

    /// Plain text for search and export, with option names looked up in `options`.
    public func display(for type: PropertyType?, options: [PropertyOption] = []) -> String {
        switch type {
        case nil, .text: return text
        case .url: return url
        case .number: return number.map { $0.formatted() } ?? ""
        case .date:
            guard let date else { return "" }
            let start = date.formatted(date: .abbreviated, time: .omitted)
            guard let dateEnd else { return start }
            return start + " → " + dateEnd.formatted(date: .abbreviated, time: .omitted)
        case .checkbox: return bool ? "✓" : ""
        case .select, .status, .multiSelect, .person:
            return optionIDs.compactMap { id in options.first { $0.id == id }?.name }.joined(separator: ", ")
        case .relation, .formula, .rollup, .uniqueID:
            return text
        case .createdTime, .editedTime:
            return date.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? ""
        }
    }
}

extension ViewFilter {
    /// Whether a value meets this condition.
    public func matches(_ value: CellValue, type: PropertyType?, calendar: Calendar = .current) -> Bool {
        let empty = value.isEmpty(for: type)
        switch op {
        case .isEmpty: return empty
        case .isNotEmpty: return !empty
        case .checked: return value.bool
        case .unchecked: return !value.bool
        default: break
        }
        // A condition without its value yet doesn't hide anything.
        switch type {
        case nil, .text, .url:
            let needle = text.trimmingCharacters(in: .whitespaces)
            guard !needle.isEmpty else { return true }
            let haystack = type == .url ? value.url : value.text
            let found = haystack.localizedStandardContains(needle)
            return op == .doesNotContain ? !found : found
        case .number:
            guard let number else { return true }
            guard let actual = value.number else { return false }
            switch op {
            case .greaterThan: return actual > number
            case .lessThan: return actual < number
            default: return actual == number
            }
        case .select, .status:
            guard let optionID else { return true }
            let hit = value.optionIDs.contains(optionID)
            return op == .notEquals ? !hit : hit
        case .multiSelect:
            guard let optionID else { return true }
            let hit = value.optionIDs.contains(optionID)
            return op == .doesNotContain ? !hit : hit
        case .person:
            guard let optionID else { return true }
            // "Me" is whoever is looking; with nobody signed in it matches no one.
            let wanted = optionID == People.me ? People.currentID : optionID
            let hit = wanted.map(value.optionIDs.contains) ?? false
            return op == .doesNotContain ? !hit : hit
        case .date, .createdTime, .editedTime:
            guard let date else { return true }
            guard let actual = value.date else { return false }
            switch op {
            case .before: return calendar.startOfDay(for: actual) < calendar.startOfDay(for: date)
            case .after: return calendar.startOfDay(for: actual) > calendar.startOfDay(for: date)
            default: return calendar.isDate(actual, inSameDayAs: date)
            }
        case .checkbox, .relation:
            return true
        case .uniqueID:
            guard let number else { return true }
            guard let actual = value.number else { return false }
            switch op {
            case .greaterThan: return actual > number
            case .lessThan: return actual < number
            default: return actual == number
            }
        case .formula, .rollup:
            let needle = text.trimmingCharacters(in: .whitespaces)
            switch op {
            case .contains, .doesNotContain:
                guard !needle.isEmpty else { return true }
                let found = value.text.localizedStandardContains(needle)
                return op == .doesNotContain ? !found : found
            case .greaterThan, .lessThan:
                guard let number else { return true }
                guard let actual = value.number else { return false }
                return op == .greaterThan ? actual > number : actual < number
            default:
                if let number, let actual = value.number { return actual == number }
                guard !needle.isEmpty else { return true }
                return value.text.compare(needle, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }
        }
    }
}

extension CellValue {
    /// Orders two values of a property type. Blanks go last whichever the direction, which the
    /// caller handles; options follow their order in `options`.
    public static func compare(_ a: CellValue, _ b: CellValue, type: PropertyType?, options: [PropertyOption] = []) -> ComparisonResult {
        switch type {
        case nil, .text:
            return a.text.localizedStandardCompare(b.text)
        case .url:
            return a.url.localizedStandardCompare(b.url)
        case .number:
            return order(a.number ?? 0, b.number ?? 0)
        case .date, .createdTime, .editedTime:
            return order(a.date ?? .distantPast, b.date ?? .distantPast)
        case .uniqueID:
            return order(a.number ?? 0, b.number ?? 0)
        case .formula, .rollup, .relation:
            if let x = a.number, let y = b.number { return order(x, y) }
            if let x = a.date, let y = b.date { return order(x, y) }
            return a.text.localizedStandardCompare(b.text)
        case .checkbox:
            return order(a.bool ? 1 : 0, b.bool ? 1 : 0)
        case .select, .status, .multiSelect:
            func rank(_ value: CellValue) -> Int {
                guard let first = value.optionIDs.first else { return Int.max }
                return options.firstIndex { $0.id == first } ?? Int.max
            }
            return order(rank(a), rank(b))
        case .person:
            // By the first person's name; the same name orders by who comes next.
            func names(_ value: CellValue) -> String {
                value.optionIDs.compactMap { id in options.first { $0.id == id }?.name }.joined(separator: "\u{1}")
            }
            return names(a).localizedStandardCompare(names(b))
        }
    }

    private static func order<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
        a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
    }
}
