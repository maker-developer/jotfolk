import SwiftUI
import UserNotifications
import JotfolkDesign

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

/// Only while iOS keeps the app quiet: one line saying who can't reach the person, and the way to
/// change it.
struct NoticePermissionRow: View {
    let title: LocalizedStringKey
    @Environment(\.scenePhase) private var scenePhase
    @State private var status: UNAuthorizationStatus?

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Group {
            if status == .denied || status == .notDetermined {
                Button {
                    Task {
                        await NoticePermission.ask()
                        await read()
                    }
                } label: {
                    HStack(spacing: Theme.Space.m) {
                        Image(systemName: "bell.slash")
                            .font(.system(size: Theme.Size.title))
                            .foregroundStyle(Theme.graphite)
                        Text(title)
                            .font(.jfBody)
                            .foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: Theme.Space.s)
                        Text("Turn On")
                            .font(.jfBody.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    .padding(.horizontal, Theme.Space.l)
                    .frame(minHeight: 52)
                    .background(Theme.paper, in: .capsule)
                    .contentShape(.capsule)
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.pressableRow)
                .transition(.opacity)
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await read()
        }
    }

    private func read() async {
        let now = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        withAnimation(status == nil ? nil : Theme.Motion.standard) { status = now }
    }
}
