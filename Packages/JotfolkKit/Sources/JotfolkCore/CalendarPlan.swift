import Foundation

// What the calendar works out, away from any screen: the weeks a month is printed in, how tasks
// that fall at the same time stand side by side, where a finger on the hours lands, how late
// tasks are spread over the next days, and the coming days of what repeats.

/// How the calendar is seen, from the closest to the furthest.
public enum CalendarMode: String, CaseIterable, Codable, Sendable {
    case agenda, week, month, year

    /// The next one closer or further, or `nil` at either end.
    public func stepped(_ step: Int) -> CalendarMode? {
        let all = Self.allCases, at = all.firstIndex(of: self)! + step
        return all.indices.contains(at) ? all[at] : nil
    }
}

public enum CalendarDays {
    /// The first day of `day`'s month, `months` away.
    public static func month(of day: DueDay, adding months: Int = 0) -> DueDay {
        let count = day.year * 12 + day.month - 1 + months
        return DueDay(year: Int((Double(count) / 12).rounded(.down)), month: ((count % 12) + 12) % 12 + 1, day: 1)
    }

    /// Whole months from `a`'s to `b`'s.
    public static func months(from a: DueDay, to b: DueDay) -> Int { (b.year - a.year) * 12 + b.month - a.month }

    /// The first day of `day`'s week, on the person's own first weekday.
    public static func week(of day: DueDay, calendar: Calendar = .current) -> DueDay {
        let weekday = calendar.component(.weekday, from: day.date(calendar: calendar))
        return day.adding(days: -((weekday - calendar.firstWeekday + 7) % 7), calendar: calendar)
    }

    public static func weekDays(of day: DueDay, calendar: Calendar = .current) -> [DueDay] {
        let first = week(of: day, calendar: calendar)
        return (0..<7).map { first.adding(days: $0, calendar: calendar) }
    }

    /// A month in whole weeks, with the days of the months around that fill the first and last.
    public static func weeks(ofMonth month: DueDay, calendar: Calendar = .current) -> [[DueDay]] {
        let start = DueDay(year: month.year, month: month.month, day: 1), next = Self.month(of: start, adding: 1)
        var weeks: [[DueDay]] = [], first = week(of: start, calendar: calendar)
        while first < next {
            let days = (0..<7).map { first.adding(days: $0, calendar: calendar) }
            weeks.append(days)
            first = first.adding(days: 7, calendar: calendar)
        }
        return weeks
    }

    /// The same number in another month, or its last day when it's shorter.
    public static func same(_ day: Int, in month: DueDay, calendar: Calendar = .current) -> DueDay {
        let length = calendar.range(of: .day, in: .month, for: DueDay(year: month.year, month: month.month, day: 1).date(calendar: calendar))?.count ?? 28
        return DueDay(year: month.year, month: month.month, day: min(max(day, 1), length))
    }
}

// MARK: - The hours

extension ReminderTime {
    /// Minutes since midnight.
    public var minutes: Int { hour * 60 + minute }

    public init(minutes: Int) {
        let minutes = min(max(minutes, 0), 24 * 60 - 1)
        self.init(hour: minutes / 60, minute: minutes % 60)
    }

    /// Where a finger over the hours lands: the nearest quarter, never past the last one.
    public static func snapped(minutes: Double, step: Int = 15) -> ReminderTime {
        let snapped = Int((minutes / Double(step)).rounded()) * step
        return ReminderTime(minutes: min(max(snapped, 0), 24 * 60 - step))
    }
}

public enum HourLanes {
    public struct Span: Sendable, Equatable {
        public var id: UUID
        /// Minutes since midnight.
        public var start: Int
        public var end: Int

        public init(id: UUID, start: Int, end: Int) {
            self.id = id
            self.start = start
            self.end = end
        }
    }

    public struct Place: Sendable, Equatable {
        public var lane: Int
        /// How many stand side by side here.
        public var lanes: Int

        public init(lane: Int, lanes: Int) {
            self.lane = lane
            self.lanes = lanes
        }
    }

    /// What overlaps shares the width, side by side; what doesn't has it all.
    public static func layout(_ spans: [Span]) -> [UUID: Place] {
        var places: [UUID: Place] = [:]
        var group: [(id: UUID, lane: Int)] = [], ends: [Int] = [], groupEnd = Int.min
        func close() {
            for item in group { places[item.id] = Place(lane: item.lane, lanes: ends.count) }
            group = []
            ends = []
        }
        // Those that start and end together keep the order they came in.
        for (_, span) in spans.enumerated().sorted(by: { ($0.element.start, -$0.element.end, $0.offset) < ($1.element.start, -$1.element.end, $1.offset) }) {
            if span.start >= groupEnd { close(); groupEnd = Int.min }
            let lane = ends.firstIndex { $0 <= span.start } ?? ends.count
            if lane == ends.count { ends.append(span.end) } else { ends[lane] = span.end }
            group.append((span.id, lane))
            groupEnd = max(groupEnd, span.end)
        }
        close()
        return places
    }
}

// MARK: - Late tasks

public enum LateSpread {
    /// A day for each of `count` late tasks, from today on: always the one with least to do, and
    /// the nearest of those, so nothing piles up.
    public static func days(for count: Int, load: [DueDay: Int], today: DueDay, over span: Int = 5, calendar: Calendar = .current) -> [DueDay] {
        let days = (0..<max(span, 1)).map { today.adding(days: $0, calendar: calendar) }
        var load = load, chosen: [DueDay] = []
        for _ in 0..<max(count, 0) {
            let day = days.min { (load[$0, default: 0], $0) < (load[$1, default: 0], $1) }!
            load[day, default: 0] += 1
            chosen.append(day)
        }
        return chosen.sorted()
    }
}

// MARK: - What repeats

extension RepeatRule {
    /// The days it comes back on after `due`, from `first` to `last`, both included.
    public func days(after due: DueDay, from first: DueDay, through last: DueDay, calendar: Calendar = .current) -> [DueDay] {
        var days: [DueDay] = []
        var day = next(after: max(due, first.adding(days: -1, calendar: calendar)), calendar: calendar)
        while day <= last {
            days.append(day)
            day = next(after: day, calendar: calendar)
        }
        return days
    }
}
