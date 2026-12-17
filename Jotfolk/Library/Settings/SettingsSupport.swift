import SwiftUI
import JotfolkCore

// What the app needs from the settings outside the settings screens: the current account's
// settings for code that isn't a view (reminders, the editor, the trash), and the SwiftUI side
// of the appearance.

/// The open account's settings, read fresh each time (see `Preferences.Account`).
@MainActor
enum AccountPreferences {
    static var current: Preferences.Account {
        Preferences.Account(AccountSpaces.shared.current?.defaults ?? .standard)
    }
}

extension Appearance {
    /// What `preferredColorScheme` takes: `nil` follows the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension ReminderTime {
    /// The quick reminder choices: the person's own time first (9:00 unless changed in
    /// Settings), then early afternoon and evening, without repeating one.
    @MainActor
    static var quickChoices: [ReminderTime] {
        var choices = [AccountPreferences.current.reminderTime]
        for time in [ReminderTime.morning, .afternoon, .evening] where !choices.contains(time) {
            choices.append(time)
        }
        return Array(choices.prefix(3))
    }
}

extension Preferences.Account {
    /// Whether the bell lists activity of this kind.
    func showsInBell(_ kind: ActivityItem.Kind) -> Bool {
        switch kind {
        case .mention, .reply: bellMentions
        case .comment: bellComments
        case .assigned: bellAssignments
        }
    }
}
