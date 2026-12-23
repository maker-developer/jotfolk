import SwiftUI
import UserNotifications
import JotfolkCore
import JotfolkDesign

/// Account › Settings › Notifications: what may reach the person with the app closed, and which
/// activity the bell lists. That iOS is keeping them quiet is said only while it is.
struct NotificationSettings: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Preferences.Key.reminders) private var reminders = true
    @AppStorage(Preferences.Key.agentNotices) private var agentNotices = true
    @AppStorage(Preferences.Key.bellMentions) private var bellMentions = true
    @AppStorage(Preferences.Key.bellComments) private var bellComments = true
    @AppStorage(Preferences.Key.bellAssignments) private var bellAssignments = true
    @State private var status: UNAuthorizationStatus?

    var body: some View {
        SettingsPage("Notifications") {
            if status == .denied || status == .notDetermined {
                NoticePermissionRow { allow() }
                    .transition(.opacity)
            }

            SettingsGroup("With the App Closed") {
                SettingsToggle(Text("Task Reminders"), isOn: $reminders)
                SettingsToggle(Text("Jot and Your Agents"), subtitle: Text("When they finish or need you."), isOn: $agentNotices)
            }

            SettingsGroup("In the Bell") {
                SettingsToggle(Text("Mentions and Replies"), isOn: $bellMentions)
                SettingsToggle(Text("Comments on My Pages"), isOn: $bellComments)
                SettingsToggle(Text("Rows Assigned to Me"), isOn: $bellAssignments)
            }
        }
        // Reminders come and go with the switch, at once.
        .onChange(of: reminders) { ReminderScheduler.shared.refreshSoon(after: .zero) }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await read()
        }
    }

    private func read() async {
        let now = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        withAnimation(status == nil ? nil : Theme.Motion.standard) { status = now }
    }

    private func allow() {
        Task {
            await NoticePermission.ask()
            await read()
        }
    }
}

/// Turning notifications on: iOS asks the first time; after a no, only its Settings can.
@MainActor
enum NoticePermission {
    static func ask() async {
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = await ReminderScheduler.shared.ensureAuthorization()
            ReminderScheduler.shared.refreshSoon(after: .zero)
            return
        }
        #if os(iOS)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { await UIApplication.shared.open(url) }
        #endif
    }
}
