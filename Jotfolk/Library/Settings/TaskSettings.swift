import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Account › Settings › Tasks and Reminders: the time reminders take unless another is picked,
/// alarms, and what Calendar keeps.
struct TaskSettings: View {
    @AppStorage(Preferences.Key.reminderTime) private var reminderTime = ReminderTime.morning.string
    @AppStorage(Preferences.Key.alarmByDefault) private var alarmByDefault = false
    @AppStorage(Preferences.Key.showDoneInToday) private var showDoneInToday = true

    private var time: ReminderTime { ReminderTime(string: reminderTime) ?? .morning }

    var body: some View {
        SettingsPage("Tasks and Reminders", summary: "When Jotfolk reminds you, and what Calendar keeps.", ink: .sage, glyph: .listTodo) {
            SettingsGroup("Reminders", footer: Text(DayLine.text(for: time))) {
                SettingsRow(Text("Usual Time"), subtitle: Text("For “Remind Me” and the first quick choice.")) {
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
                if AlarmRinger.isAvailable {
                    SettingsToggle(Text("Ring as Alarm"),
                                   subtitle: Text("New reminders ring full screen, even in silent mode."),
                                   isOn: $alarmByDefault)
                }
            }
            .animation(Theme.Motion.standard, value: reminderTime)

            SettingsGroup("Calendar", footer: Text("Tasks checked off today stay, crossed out, so the day’s progress shows.")) {
                SettingsToggle(Text("Keep Done Tasks"), isOn: $showDoneInToday)
            }
        }
    }
}

/// A line under the usual time that changes with the hour: how that time of day feels.
enum DayLine {
    static func text(for time: ReminderTime) -> LocalizedStringKey {
        switch time.hour {
        case 5..<8: "Early, before the day gets going."
        case 8..<12: "In the morning, with a fresh head."
        case 12..<15: "Around midday, between one thing and another."
        case 15..<19: "In the afternoon, while there’s still time."
        case 19..<23: "In the evening, to close the day."
        default: "At night. The assistant will be awake."
        }
    }
}
