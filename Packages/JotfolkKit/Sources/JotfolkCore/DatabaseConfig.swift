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
        case .multiSelect: [.contains, .doesNotContain, .isEmpty, .isNotEmpty]
        case .date: [.equals, .before, .after, .isEmpty, .isNotEmpty]
        case .checkbox: [.checked, .unchecked]
        case .relation: [.isEmpty, .isNotEmpty]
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

/// One condition of a view; a row shows when it meets all of them.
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
        sorts.removeAll { $0.property == property }
        hidden.removeAll { $0 == property }
        if groupBy == property { groupBy = nil }
        if dateProperty == property { dateProperty = nil }
    }
}

/// A row's value for one property, whatever its type.
public struct CellValue: Equatable, Sendable {
    public var text = ""
    public var number: Double?
    public var date: Date?
    public var bool = false
    public var optionIDs: [String] = []
    public var url = ""

    public init(text: String = "", number: Double? = nil, date: Date? = nil, bool: Bool = false, optionIDs: [String] = [], url: String = "") {
        self.text = text
        self.number = number
        self.date = date
        self.bool = bool
        self.optionIDs = optionIDs
        self.url = url
    }

    /// Whether the value is blank for a property type (`nil` = the title).
    public func isEmpty(for type: PropertyType?) -> Bool {
        switch type {
        case nil, .text: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .url: url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .number: number == nil
        case .date: date == nil
        case .checkbox: !bool
        case .select, .status, .multiSelect, .relation: optionIDs.isEmpty
        }
    }

    /// Plain text for search and export, with option names looked up in `options`.
    public func display(for type: PropertyType?, options: [PropertyOption] = []) -> String {
        switch type {
        case nil, .text: return text
        case .url: return url
        case .number: return number.map { $0.formatted() } ?? ""
        case .date: return date.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? ""
        case .checkbox: return bool ? "✓" : ""
        case .select, .status, .multiSelect, .relation:
            return optionIDs.compactMap { id in options.first { $0.id == id }?.name }.joined(separator: ", ")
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
        case .date:
            guard let date else { return true }
            guard let actual = value.date else { return false }
            switch op {
            case .before: return calendar.startOfDay(for: actual) < calendar.startOfDay(for: date)
            case .after: return calendar.startOfDay(for: actual) > calendar.startOfDay(for: date)
            default: return calendar.isDate(actual, inSameDayAs: date)
            }
        case .checkbox, .relation:
            return true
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
        case .date:
            return order(a.date ?? .distantPast, b.date ?? .distantPast)
        case .checkbox:
            return order(a.bool ? 1 : 0, b.bool ? 1 : 0)
        case .select, .status, .multiSelect, .relation:
            func rank(_ value: CellValue) -> Int {
                guard let first = value.optionIDs.first else { return Int.max }
                return options.firstIndex { $0.id == first } ?? Int.max
            }
            return order(rank(a), rank(b))
        }
    }

    private static func order<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
        a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
    }
}
