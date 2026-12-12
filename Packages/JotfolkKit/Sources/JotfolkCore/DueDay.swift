import Foundation

/// A calendar day without a time of day, used for due dates.
///
/// Stored as `"yyyy-MM-dd"` so a task due on the 15th stays due on the 15th in every time zone
/// and on every device, instead of drifting the way a stored `Date` at midnight would.
public struct DueDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses `"yyyy-MM-dd"`. Returns `nil` for anything else.
    public init?(string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// The day `date` falls on in `calendar` (and its time zone).
    public init(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    public static func today(calendar: Calendar = .current) -> DueDay {
        DueDay(Date(), calendar: calendar)
    }

    /// `"yyyy-MM-dd"`, the stored form.
    public var string: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var description: String { string }

    /// Noon on this day. Noon keeps date arithmetic clear of daylight-saving jumps.
    public func date(calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    public func adding(days: Int, calendar: Calendar = .current) -> DueDay {
        let start = date(calendar: calendar)
        let moved = calendar.date(byAdding: .day, value: days, to: start) ?? start
        return DueDay(moved, calendar: calendar)
    }

    /// Whole days from this day to `other`: positive when `other` is later.
    public func days(to other: DueDay, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: date(calendar: calendar), to: other.date(calendar: calendar)).day ?? 0
    }

    public static func < (lhs: DueDay, rhs: DueDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

extension DueDay: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let day = DueDay(string: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a yyyy-MM-dd day: \(text)")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

/// Where a task with a due date belongs in the Today list.
public enum DueSection: Int, CaseIterable, Comparable, Sendable {
    case overdue
    case today
    case tomorrow
    /// Two to seven days ahead.
    case nextDays
    case later

    public init(due: DueDay, today: DueDay, calendar: Calendar = .current) {
        let days = today.days(to: due, calendar: calendar)
        switch days {
        case ..<0: self = .overdue
        case 0: self = .today
        case 1: self = .tomorrow
        case 2...7: self = .nextDays
        default: self = .later
        }
    }

    public static func < (lhs: DueSection, rhs: DueSection) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
