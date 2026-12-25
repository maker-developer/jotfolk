import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Account › Settings › Tasks and Reminders: the time reminders take unless another is picked,
/// alarms, whether they ring, and what Calendar keeps.
struct TaskSettings: View {
    @AppStorage(Preferences.Key.reminderTime) private var reminderTime = ReminderTime.morning.string
    @AppStorage(Preferences.Key.alarmByDefault) private var alarmByDefault = false
    @AppStorage(Preferences.Key.showDoneInToday) private var showDoneInToday = true
    @AppStorage(Preferences.Key.reminders) private var reminders = true

    private var time: ReminderTime { ReminderTime(string: reminderTime) ?? .morning }

    var body: some View {
        SettingsPage("Tasks and Reminders") {
            if reminders { NoticePermissionRow("Reminders can't reach you") }

            SettingsGroup {
                SettingsToggle(Text("Task Reminders"), isOn: $reminders)
                SettingsRow(Text("Usual Time"), subtitle: Text("When you don't say another.")) {
                    HStack(spacing: Theme.Space.m) {
                        // The sky at that hour.
                        Image(systemName: DaySky.symbol(at: time.hour))
                            .font(.system(size: Theme.Size.title))
                            .foregroundStyle(Theme.graphite)
                            .contentTransition(.symbolEffect(.replace))
                            .animation(Theme.Motion.standard, value: time.hour)
                            .accessibilityHidden(true)
                        DatePicker(
                            "Usual Time",
                            selection: Binding(
                                get: { time.date(on: .today()) },
                                set: { reminderTime = ReminderTime($0).string }
                            ),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                        .tint(Theme.accent)
                    }
                }
                if AlarmRinger.isAvailable {
                    SettingsToggle(Text("Ring as Alarm"), subtitle: Text("Full screen, even in silent mode."), isOn: $alarmByDefault)
                }
                SettingsToggle(Text("Keep Done Tasks"), subtitle: Text("Today's stay in Calendar, crossed out."), isOn: $showDoneInToday)
            }
        }
        // Reminders come and go with the switch, at once.
        .onChange(of: reminders) { ReminderScheduler.shared.refreshSoon(after: .zero) }
    }
}

/// The sky at an hour of the day, as a symbol.
enum DaySky {
    static func symbol(at hour: Int) -> String {
        switch hour {
        case 5..<8: "sunrise"
        case 8..<18: "sun.max"
        case 18..<21: "sunset"
        default: "moon"
        }
    }
}
