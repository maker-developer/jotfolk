import Foundation

/// The time of day a to-do reminds you, on the day it is due.
///
/// Stored as `"HH:mm"` next to the due day, so a reminder set for 9:00 rings at 9:00 wherever
/// the device is, the way an alarm clock does.
public struct ReminderTime: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let hour: Int
    public let minute: Int

    /// Hours past 23 and minutes past 59 are clamped.
    public init(hour: Int, minute: Int = 0) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    /// Parses `"HH:mm"`. Returns `nil` for anything else.
    public init?(string: String) {
        let parts = string.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute)
        else { return nil }
        self.init(hour: hour, minute: minute)
    }

    /// The time of day `date` shows in `calendar` (and its time zone).
    public init(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        self.init(hour: parts.hour ?? 9, minute: parts.minute ?? 0)
    }

    /// The quick choices in the editor: morning, early afternoon and evening.
    public static let morning = ReminderTime(hour: 9)
    public static let afternoon = ReminderTime(hour: 13)
    public static let evening = ReminderTime(hour: 18)

    /// `"HH:mm"`, the stored form.
    public var string: String {
        String(format: "%02d:%02d", hour, minute)
    }

    public var description: String { string }

    /// The moment this time falls on `day`. In a daylight-saving gap (2:30 on the night clocks
    /// jump forward) the calendar moves it to the next valid time.
    public func date(on day: DueDay, calendar: Calendar = .current) -> Date {
        let parts = DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? day.date(calendar: calendar)
    }

    /// The first time at least `lead` minutes after `now` that falls on a multiple of `step`
    /// minutes, with the day it falls on (tomorrow, near midnight). Used for a sample reminder
    /// that rings a few minutes after the app opens.
    public static func soon(after now: Date, lead: Int = 3, step: Int = 5, calendar: Calendar = .current) -> (day: DueDay, time: ReminderTime) {
        let earliest = now.addingTimeInterval(TimeInterval(lead * 60))
        let parts = calendar.dateComponents([.hour, .minute], from: earliest)
        let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let rounded = (minutes + step - 1) / step * step
        let day = DueDay(earliest, calendar: calendar)
        if rounded >= 24 * 60 {
            return (day.adding(days: 1, calendar: calendar), ReminderTime(hour: 0, minute: 0))
        }
        return (day, ReminderTime(hour: rounded / 60, minute: rounded % 60))
    }

    public static func < (lhs: ReminderTime, rhs: ReminderTime) -> Bool {
        (lhs.hour, lhs.minute) < (rhs.hour, rhs.minute)
    }
}

extension ReminderTime: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let time = ReminderTime(string: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an HH:mm time: \(text)")
        }
        self = time
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

/// Which reminders to hand to the system. iOS keeps at most 64 pending notifications per
/// app, so only the soonest ones are scheduled; the rest follow as those ring.
public enum ReminderPlan {
    public struct Entry: Sendable, Equatable {
        public var id: UUID
        public var due: DueDay
        public var time: ReminderTime
        public var isDone: Bool

        public init(id: UUID, due: DueDay, time: ReminderTime, isDone: Bool) {
            self.id = id
            self.due = due
            self.time = time
            self.isDone = isDone
        }
    }

    public struct Alarm: Sendable, Equatable {
        public var id: UUID
        public var date: Date
    }

    /// Open entries that ring after `now`, soonest first, at most `limit`.
    public static func upcoming(_ entries: [Entry], now: Date, limit: Int = 60, calendar: Calendar = .current) -> [Alarm] {
        entries
            .filter { !$0.isDone }
            .map { Alarm(id: $0.id, date: $0.time.date(on: $0.due, calendar: calendar)) }
            .filter { $0.date > now }
            .sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
            .prefix(limit)
            .map { $0 }
    }
}
