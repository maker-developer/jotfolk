import Foundation

// The person's settings (Account › Settings): what each one can be, its default, and where it
// is kept. Free of any UI, so the rules can be tested anywhere.
//
// Two kinds:
// - The device's own (`Preferences.Device`): appearance, sounds, vibration. Kept in the
//   device's standard defaults, the same for every account on it.
// - The account's (`Preferences.Account`): week start, reminder time, Today, the bell and the
//   trash. Kept in the account's own defaults suite (see the app's `AccountSpace`), so two
//   accounts on one device don't share them.

public enum Preferences {
    /// The keys, as stored in `UserDefaults`.
    public enum Key {
        // Device
        public static let appearance = "settings.appearance"
        public static let sounds = "sounds.enabled"
        public static let haptics = "haptics.enabled"
        // Account
        public static let weekStart = "settings.weekStart"
        public static let reminderTime = "settings.reminderTime"
        public static let alarmByDefault = "settings.alarmByDefault"
        public static let showDoneInToday = "settings.showDoneInToday"
        public static let reminders = "settings.notify.reminders"
        public static let agentNotices = "settings.notify.agents"
        public static let bellMentions = "settings.bell.mentions"
        public static let bellComments = "settings.bell.comments"
        public static let bellAssignments = "settings.bell.assignments"
        public static let autoEmptyTrash = "settings.autoEmptyTrash"
    }

    /// How many days a page stays in the trash before it goes on its own.
    public static let trashDays = 30
}

// MARK: - Appearance

/// Light, dark, or whatever the system shows.
public enum Appearance: String, CaseIterable, Sendable {
    case system, light, dark
}

// MARK: - Week start

/// The day weeks start on in calendars, timelines and date pickers.
public enum WeekStart: String, CaseIterable, Sendable {
    /// The region's own first day.
    case system, monday, sunday, saturday

    /// `Calendar.firstWeekday` for this choice (1 is Sunday), or `nil` for the region's.
    public var firstWeekday: Int? {
        switch self {
        case .system: nil
        case .sunday: 1
        case .monday: 2
        case .saturday: 7
        }
    }

    /// `base` with this week start.
    public func applied(to base: Calendar) -> Calendar {
        var calendar = base
        if let firstWeekday { calendar.firstWeekday = firstWeekday }
        return calendar
    }
}

// MARK: - Reading

extension Preferences {
    /// The device's settings, read from `defaults` (the standard ones in the app).
    public struct Device: Equatable, Sendable {
        public var appearance: Appearance
        public var sounds: Bool
        public var haptics: Bool

        public init(_ defaults: UserDefaults) {
            appearance = defaults.string(forKey: Key.appearance).flatMap(Appearance.init(rawValue:)) ?? .system
            sounds = defaults.object(forKey: Key.sounds) as? Bool ?? true
            haptics = defaults.object(forKey: Key.haptics) as? Bool ?? true
        }
    }

    /// The account's settings, read from its defaults suite.
    public struct Account: Equatable, Sendable {
        public var weekStart: WeekStart
        public var reminderTime: ReminderTime
        public var alarmByDefault: Bool
        public var showDoneInToday: Bool
        public var reminders: Bool
        /// Whether Jot and the agents may tell the person something with the app closed.
        public var agentNotices: Bool
        public var bellMentions: Bool
        public var bellComments: Bool
        public var bellAssignments: Bool
        public var autoEmptyTrash: Bool

        public init(_ defaults: UserDefaults) {
            weekStart = defaults.string(forKey: Key.weekStart).flatMap(WeekStart.init(rawValue:)) ?? .system
            reminderTime = defaults.string(forKey: Key.reminderTime).flatMap(ReminderTime.init(string:)) ?? .morning
            alarmByDefault = defaults.bool(forKey: Key.alarmByDefault)
            showDoneInToday = defaults.object(forKey: Key.showDoneInToday) as? Bool ?? true
            reminders = defaults.object(forKey: Key.reminders) as? Bool ?? true
            agentNotices = defaults.object(forKey: Key.agentNotices) as? Bool ?? true
            bellMentions = defaults.object(forKey: Key.bellMentions) as? Bool ?? true
            bellComments = defaults.object(forKey: Key.bellComments) as? Bool ?? true
            bellAssignments = defaults.object(forKey: Key.bellAssignments) as? Bool ?? true
            autoEmptyTrash = defaults.object(forKey: Key.autoEmptyTrash) as? Bool ?? true
        }
    }

    /// Puts every account setting back to its default.
    public static func resetAccount(_ defaults: UserDefaults) {
        for key in [Key.weekStart, Key.reminderTime, Key.alarmByDefault, Key.showDoneInToday, Key.reminders, Key.agentNotices,
                    Key.bellMentions, Key.bellComments, Key.bellAssignments, Key.autoEmptyTrash] {
            defaults.removeObject(forKey: key)
        }
    }
}
