import Testing
import Foundation
@testable import JotfolkCore

@Suite struct PreferencesTests {
    private func freshDefaults() -> UserDefaults {
        let name = "jotfolk.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func defaultsWhenNothingIsStored() {
        let defaults = freshDefaults()
        let device = Preferences.Device(defaults)
        #expect(device.appearance == .system)
        #expect(device.sounds && device.haptics)
        let account = Preferences.Account(defaults)
        #expect(account.weekStart == .system)
        #expect(account.reminderTime == .morning)
        #expect(!account.alarmByDefault)
        #expect(account.showDoneInToday && account.reminders && account.autoEmptyTrash)
        #expect(account.bellMentions && account.bellComments && account.bellAssignments)
    }

    @Test func readsWhatIsStoredAndIgnoresJunk() {
        let defaults = freshDefaults()
        defaults.set("dark", forKey: Preferences.Key.appearance)
        defaults.set(false, forKey: Preferences.Key.haptics)
        defaults.set("monday", forKey: Preferences.Key.weekStart)
        defaults.set("07:30", forKey: Preferences.Key.reminderTime)
        defaults.set(false, forKey: Preferences.Key.bellComments)
        #expect(Preferences.Device(defaults).appearance == .dark)
        #expect(!Preferences.Device(defaults).haptics)
        let account = Preferences.Account(defaults)
        #expect(account.weekStart == .monday)
        #expect(account.reminderTime == ReminderTime(hour: 7, minute: 30))
        #expect(!account.bellComments)

        defaults.set("purple", forKey: Preferences.Key.appearance)
        defaults.set("25:99", forKey: Preferences.Key.reminderTime)
        #expect(Preferences.Device(defaults).appearance == .system)
        #expect(Preferences.Account(defaults).reminderTime == .morning)
    }

    @Test func weekStartSetsTheCalendar() {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.firstWeekday = 1
        #expect(WeekStart.monday.applied(to: gregorian).firstWeekday == 2)
        #expect(WeekStart.saturday.applied(to: gregorian).firstWeekday == 7)
        #expect(WeekStart.system.applied(to: gregorian).firstWeekday == 1)
    }

    @Test func resetPutsTheAccountBack() {
        let defaults = freshDefaults()
        defaults.set("sunday", forKey: Preferences.Key.weekStart)
        defaults.set(true, forKey: Preferences.Key.alarmByDefault)
        defaults.set("dark", forKey: Preferences.Key.appearance)
        Preferences.resetAccount(defaults)
        #expect(Preferences.Account(defaults) == Preferences.Account(freshDefaults()))
        // The device's own settings aren't the account's to reset.
        #expect(Preferences.Device(defaults).appearance == .dark)
    }
}
