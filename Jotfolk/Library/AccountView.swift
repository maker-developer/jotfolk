import SwiftUI
import SwiftData
import UserNotifications
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The person's account and settings: their name at the top, to edit in place, and who they
/// signed in as; what they've been writing (a map of the last weeks, the streak, pages and tasks
/// done); how sync is going; the settings, each its own screen (`Settings/`); the assistant,
/// privacy and their data; about; and, at the foot, signing out and, quieter, deleting the
/// account.
/// The rows sit straight on the white page, each with an outline Apple symbol on paper
/// (`AccountParts.swift`), like Pages and Today.
struct AccountView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @AppStorage("account.name") private var name = ""
    @State private var showsJotSettings = false
    @State private var isConfirmingSignOut = false
    @State private var showsDeleteAccount = false
    @State private var notificationsAllowed: Bool?
    #if DEBUG
    @State private var showsAIDemo = false
    @State private var debugScreen: DebugSettingsScreen?
    #endif
    /// The name as last sent to the account.
    @State private var sentName: String?

    private var cloud: CloudAccount { CloudAccount.shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    AccountHeader(
                        name: $name,
                        email: cloud.email ?? cloud.session?.displayName ?? "",
                        provider: cloud.isSignedIn ? cloud.providerName : ""
                    )
                    .jfArrival(0)

                    AccountActivitySection()
                        .jfArrival(1)

                    if let sync = AccountSpaces.shared.current?.sync {
                        AccountGroup {
                            SyncStatusRow(sync: sync)
                        }
                        .jfArrival(2)
                    }

                    AccountGroup("Settings") {
                        NavigationLink { GeneralSettings() } label: {
                            AccountRow(title: Text("General"), subtitle: Text("Appearance and calendar"), opens: true) {
                                AccountIcon("gearshape")
                            }
                        }
                        .buttonStyle(.pressableRow)

                        NavigationLink { TaskSettings() } label: {
                            AccountRow(title: Text("Tasks and Reminders"), subtitle: Text("Usual time, alarms, Today"), opens: true) {
                                AccountIcon("checklist.unchecked")
                            }
                        }
                        .buttonStyle(.pressableRow)

                        NavigationLink { NotificationSettings() } label: {
                            AccountRow(
                                title: Text("Notifications"),
                                detail: notificationsAllowed.map { $0 ? String(localized: "On") : String(localized: "Off") },
                                opens: true
                            ) {
                                AccountIcon("bell")
                            }
                        }
                        .buttonStyle(.pressableRow)

                        NavigationLink { SoundSettings() } label: {
                            AccountRow(title: Text("Sounds and Vibration"), opens: true) {
                                AccountIcon("speaker.wave.2")
                            }
                        }
                        .buttonStyle(.pressableRow)
                    }
                    .jfArrival(3)

                    AccountGroup("Assistant and Your Data") {
                        Button { showsJotSettings = true } label: {
                            AccountRow(title: Text("Assistant"), subtitle: Text("Conversations and usage"), opens: true) {
                                AccountIcon(AssistantMark.symbol)
                            }
                        }
                        .buttonStyle(.pressableRow)

                        NavigationLink { PrivacySettings() } label: {
                            AccountRow(title: Text("Privacy and the Web"), subtitle: Text("AI links, published pages, forms"), opens: true) {
                                AccountIcon("lock")
                            }
                        }
                        .buttonStyle(.pressableRow)

                        NavigationLink { DataSettings() } label: {
                            AccountRow(title: Text("Your Data"), subtitle: Text("Pages, import, trash"), opens: true) {
                                AccountIcon("folder")
                            }
                        }
                        .buttonStyle(.pressableRow)
                    }
                    .jfArrival(4)

                    AccountGroup {
                        NavigationLink { AboutJotfolk() } label: {
                            AccountRow(title: Text("About Jotfolk"), opens: true) {
                                AccountIcon("info.circle")
                            }
                        }
                        .buttonStyle(.pressableRow)
                    }
                    .jfArrival(5)

                    VStack(spacing: Theme.Space.l) {
                        AccountGroup {
                            Button { isConfirmingSignOut = true } label: {
                                AccountRow(title: Text("Sign Out")) {
                                    AccountIcon("rectangle.portrait.and.arrow.right")
                                }
                            }
                            .buttonStyle(.pressableRow)
                        }

                        // Deleting is quiet text, away from everything else, so it isn't hit by a slip.
                        Button { showsDeleteAccount = true } label: {
                            Text("Delete Account")
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.overdue)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: Theme.Control.touch)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.pressable)

                        Text(verbatim: "Jotfolk \(Self.version)")
                            .font(.caption)
                            .foregroundStyle(Theme.graphite.opacity(0.85))
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.top, Theme.Space.s)
                    .jfArrival(6)
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxl)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
            .navigationTitle("Account")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .accessibilityLabel(Text("Close"))
                }
            }
            .sheet(isPresented: $showsJotSettings) { JotDetailsSheet(showsConversation: false) }
            #if DEBUG
            // Screenshots: `-aiDemo` opens Connect AI with sample links, `-settings <name>` a
            // settings screen.
            .sheet(isPresented: $showsAIDemo) { ConnectAISheet() }
            .onAppear { if ConnectAISheet.isDemo { showsAIDemo = true } }
            .navigationDestination(item: $debugScreen) { screen in screen.view }
            .onAppear { debugScreen = DebugSettingsScreen.fromArguments }
            #endif
            .sheet(isPresented: $showsDeleteAccount) { DeleteAccountSheet() }
            .confirmationDialog("Sign out of Jotfolk?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    dismiss()
                    cloud.signOut()
                }
            } message: {
                Text("Your pages stay in your account.")
            }
            .task(id: name) {
                // A second after the last letter typed, the name goes to the account.
                guard let sentName else {
                    self.sentName = name
                    return
                }
                guard name != sentName, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                self.sentName = name
                await cloud.setProfileName(name)
            }
            .task {
                let settings = await UNUserNotificationCenter.current().notificationSettings()
                notificationsAllowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 600)
        #endif
    }

    private func openNotificationSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
        #endif
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

/// How the account's sync is going. Tapping it syncs now.
private struct SyncStatusRow: View {
    let sync: AccountSync
    @State private var syncedCount = 0

    var body: some View {
        Button { sync.syncNow() } label: {
            // "Synced 2 minutes ago" keeps up while the sheet is open.
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                AccountRow(title: Text("Sync"), subtitle: Text(detail)) {
                    AccountIcon {
                        SyncMark(isWorking: sync.isWorking, done: syncedCount, size: Theme.Icon.s + 2)
                    }
                }
            }
        }
        .buttonStyle(.pressableRow)
        // Each sync that ends well draws the check again.
        .onChange(of: sync.isWorking) { _, working in
            if !working, sync.status == .idle { syncedCount += 1 }
        }
    }

    private var detail: String {
        switch sync.status {
        case .idle:
            if let last = sync.lastSynced {
                String(localized: "Synced \(last.formatted(.relative(presentation: .named)))")
            } else {
                String(localized: "Getting ready to sync…")
            }
        case .syncing: String(localized: "Syncing…")
        case .offline: String(localized: "Offline")
        case .failed(let message): String(localized: "Couldn't sync: \(message)")
        }
    }
}

/// The person's initials in a soft circle, or an outline person when there is no name yet.
struct AccountAvatar: View {
    let name: String
    var size: CGFloat = 32

    private var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    var body: some View {
        ZStack {
            Circle().fill(Theme.accent.opacity(0.16))
            if initials.isEmpty {
                Image(systemName: "person")
                    .font(.system(size: size * 0.42, weight: .regular))
                    .foregroundStyle(Theme.accent)
            } else {
                Text(initials)
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.accent)
            }
        }
        .frame(width: size, height: size)
    }
}

#if DEBUG
/// `-settings general|tasks|notifications|sounds|privacy|data|about`: opens that settings screen
/// on top of Account, for screenshots (with `-homeSheet account`).
enum DebugSettingsScreen: String, Hashable, Identifiable {
    case general, tasks, notifications, sounds, privacy, data, about
    var id: String { rawValue }

    static var fromArguments: DebugSettingsScreen? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-settings"), index + 1 < arguments.count else { return nil }
        return DebugSettingsScreen(rawValue: arguments[index + 1])
    }

    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .general: GeneralSettings()
        case .tasks: TaskSettings()
        case .notifications: NotificationSettings()
        case .sounds: SoundSettings()
        case .privacy: PrivacySettings()
        case .data: DataSettings()
        case .about: AboutJotfolk()
        }
    }
}
#endif
