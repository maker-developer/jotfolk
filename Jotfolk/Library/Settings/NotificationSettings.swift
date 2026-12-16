import SwiftUI
import UserNotifications
import JotfolkCore
import JotfolkDesign

/// Account › Settings › Notifications: whether iOS lets Jotfolk notify, reminders, and which
/// activity the bell lists.
struct NotificationSettings: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Preferences.Key.reminders) private var reminders = true
    @AppStorage(Preferences.Key.bellMentions) private var bellMentions = true
    @AppStorage(Preferences.Key.bellComments) private var bellComments = true
    @AppStorage(Preferences.Key.bellAssignments) private var bellAssignments = true
    @State private var allowed: Bool?

    var body: some View {
        SettingsPage("Notifications", summary: "What reaches you, and what the bell keeps.", ink: .rose, glyph: .bellClassic) {
            #if os(iOS)
            SettingsGroup(footer: (allowed == false ? Text("Notifications are off for Jotfolk in the iPhone’s settings, so reminders can’t reach you.") : Text("Jotfolk asks the first time you set a reminder."))) {
                Button(action: openSystemSettings) {
                    SettingsRow(Text("Allowed in iOS"), detail: allowed.map { $0 ? String(localized: "On") : String(localized: "Off") }, opens: true)
                }
                .buttonStyle(.pressableRow)
            }
            #endif

            SettingsGroup("On This Device") {
                SettingsToggle(Text("Task Reminders"), subtitle: Text("A notification at each to-do’s time."), isOn: $reminders)
            }

            SettingsGroup("In the Bell", footer: Text("What people do on pages you share shows in the bell on Home.")) {
                SettingsToggle(Text("Mentions and Replies"), isOn: $bellMentions)
                SettingsToggle(Text("Comments on My Pages"), isOn: $bellComments)
                SettingsToggle(Text("Rows Assigned to Me"), isOn: $bellAssignments)
            }
        }
        // Reminders come and go with the switch, at once.
        .onChange(of: reminders) { ReminderScheduler.shared.refreshSoon(after: .zero) }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            allowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        }
    }

    #if os(iOS)
    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
    }
    #endif
}
