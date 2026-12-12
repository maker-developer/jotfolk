import Foundation

/// How often a dated to-do comes back. Checking off a repeating to-do moves it to its next
/// day instead of leaving it done.
///
/// Weekly and monthly rules keep the weekday or day of the month they started on, so
/// postponing one occurrence doesn't shift the ones after it, and a task on the 31st comes
/// back on the last day of shorter months and on the 31st again when there is one.
public enum RepeatRule: Hashable, Sendable, CustomStringConvertible {
    case daily
    /// Monday to Friday.
    case weekdays
    /// Every week on `weekday` (1 = Sunday … 7 = Saturday, as in the Gregorian calendar).
    case weekly(weekday: Int)
    /// Every month on `day` (1…31), or the month's last day when it is shorter.
    case monthly(day: Int)

    /// Parses the stored form: `daily`, `weekdays`, `weekly-2`, `monthly-31`.
    public init?(string: String) {
        switch string {
        case "daily": self = .daily
        case "weekdays": self = .weekdays
        default:
            let parts = string.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count == 2, let value = Int(parts[1]) else { return nil }
            switch parts[0] {
            case "weekly" where (1...7).contains(value): self = .weekly(weekday: value)
            case "monthly" where (1...31).contains(value): self = .monthly(day: value)
            default: return nil
            }
        }
    }

    /// The stored form.
    public var string: String {
        switch self {
        case .daily: "daily"
        case .weekdays: "weekdays"
        case .weekly(let weekday): "weekly-\(weekday)"
        case .monthly(let day): "monthly-\(day)"
        }
    }

    public var description: String { string }

    /// The same kind of rule, set to the weekday or day of the month of `day`.
    public func anchored(to day: DueDay, calendar: Calendar = .current) -> RepeatRule {
        switch self {
        case .daily, .weekdays: self
        case .weekly: .weekly(weekday: Self.weekday(of: day, calendar: calendar))
        case .monthly: .monthly(day: day.day)
        }
    }

    /// Whether the task can fall on `day`.
    public func matches(_ day: DueDay, calendar: Calendar = .current) -> Bool {
        switch self {
        case .daily:
            return true
        case .weekdays:
            let weekday = Self.weekday(of: day, calendar: calendar)
            return weekday != 1 && weekday != 7
        case .weekly(let weekday):
            return Self.weekday(of: day, calendar: calendar) == weekday
        case .monthly(let anchor):
            return day.day == min(anchor, Self.length(ofMonthOf: day, calendar: calendar))
        }
    }

    /// The first day after `day` the task falls on.
    public func next(after day: DueDay, calendar: Calendar = .current) -> DueDay {
        switch self {
        case .monthly(let anchor):
            var year = day.year
            var month = day.month
            // This month, if its occurrence is still ahead; otherwise next month.
            let thisMonth = DueDay(year: year, month: month, day: min(anchor, Self.length(ofMonthOf: day, calendar: calendar)))
            if day < thisMonth { return thisMonth }
            month += 1
            if month > 12 { month = 1; year += 1 }
            let first = DueDay(year: year, month: month, day: 1)
            return DueDay(year: year, month: month, day: min(anchor, Self.length(ofMonthOf: first, calendar: calendar)))
        default:
            var candidate = day.adding(days: 1, calendar: calendar)
            while !matches(candidate, calendar: calendar) {
                candidate = candidate.adding(days: 1, calendar: calendar)
            }
            return candidate
        }
    }

    /// The first day on or after `day` the task falls on: where a repeating task starts.
    public func first(onOrAfter day: DueDay, calendar: Calendar = .current) -> DueDay {
        matches(day, calendar: calendar) ? day : next(after: day, calendar: calendar)
    }

    /// Where a repeating task due on `due` goes once it is checked off on `today`: its next
    /// day, skipping any that have already passed, so a daily task done late comes back
    /// tomorrow rather than on a day that is already over.
    public func dueAfterCompleting(_ due: DueDay, today: DueDay, calendar: Calendar = .current) -> DueDay {
        let upcoming = next(after: due, calendar: calendar)
        return upcoming > today ? upcoming : next(after: today, calendar: calendar)
    }

    private static func weekday(of day: DueDay, calendar: Calendar) -> Int {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.component(.weekday, from: day.date(calendar: gregorian))
    }

    private static func length(ofMonthOf day: DueDay, calendar: Calendar) -> Int {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.range(of: .day, in: .month, for: day.date(calendar: gregorian))?.count ?? 28
    }
}

extension RepeatRule: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let rule = RepeatRule(string: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a repeat rule: \(text)")
        }
        self = rule
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}
