import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

@main
struct JotfolkApp: App {
    init() {
        #if os(iOS)
        // First of all: nothing may draw words before it.
        TextEngine.prepare()
        #endif
        Sounds.prepare()
        DatabaseFormulas.connect()
        #if os(iOS)
        // Large titles sit a little tighter, like display type. Only the text is touched, so the
        // bars keep their system glass.
        UINavigationBar.appearance().largeTitleTextAttributes = [.kern: -0.6]
        UINavigationBar.appearance().titleTextAttributes = [.kern: -0.2]
        #endif
        // Before launch finishes, so a tap on a reminder that started the app gets through,
        // and the signed-in account's space is open for it.
        ReminderScheduler.shared.prepare()
        #if os(iOS)
        LiveIsland.shared.start()
        #endif
        #if DEBUG
        // `-screenshots`: the sample pages without an account, for screenshots in the
        // simulator. Nothing syncs.
        if ProcessInfo.processInfo.arguments.contains("-screenshots") {
            AccountSpaces.shared.openForScreenshots()
            return
        }
        #endif
        AccountSpaces.shared.follow(CloudAccount.shared)
    }

    var body: some Scene {
        // The first window opens with no target; New Window and Open in New Window give one,
        // and each of those keeps its own navigation (see `WindowRoot`).
        WindowGroup(for: WindowTarget.self) { $target in
            SignInGate(target: target)
                .environment(\.locale, .written)
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 760)
        #endif
        .commands {
            AppCommands(spaces: AccountSpaces.shared)
            PageCommands()
        }
        #if os(iOS)
        // Now and then, with the app closed, a look for what the agents brought.
        .backgroundTask(.appRefresh(AgentNotices.taskID)) { await AgentNotices.refreshInBackground() }
        #endif
        #if os(macOS)
        // ⌘, : the settings from Account, in a window of their own.
        Settings {
            SettingsWindow()
        }
        #endif
    }
}

/// An account is required: until someone signs in on this device, the sign-in screen is all
/// the app shows. Once they do, their own space opens (see `AccountSpace`); when they sign
/// out, or another account signs in, the space closes and the right one opens.
struct SignInGate: View {
    var target: WindowTarget?
    @Environment(\.scenePhase) private var scenePhase
    // The device's appearance (Account › Settings › General), for every account on it.
    @AppStorage(Preferences.Key.appearance, store: .standard) private var appearance = Appearance.system
    private var account: CloudAccount { CloudAccount.shared }
    private var spaces: AccountSpaces { AccountSpaces.shared }

    var body: some View {
        ZStack {
            if let space = spaces.current {
                WindowRoot(space: space, target: target)
                    // A new account gets fresh screens, not the last one's navigation.
                    .id(space.userID)
                    .transition(.opacity)
            } else if account.isSignedIn, let failure = spaces.failure {
                SpaceFailure(message: failure).transition(.opacity)
            } else if !account.isSignedIn {
                SignInScreen().transition(.opacity)
            }
        }
        .background(Theme.page)
        .preferredColorScheme(appearance.colorScheme)
        .animation(Theme.Motion.gentle, value: spaces.current?.userID)
        // The way in fades as soon as the session is here, before the account's pages open.
        .animation(Theme.Motion.gentle, value: account.isSignedIn)
        .animation(Theme.Motion.gentle, value: spaces.failure)
        .onChange(of: account.isSignedIn ? account.session?.userID : nil) {
            spaces.follow(account)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                // Back from iOS's Settings, or from saying yes to notifications: what waited, rings.
                ReminderScheduler.shared.refreshSoon(after: .zero)
                spaces.current?.appModel.sawThread()
                #if os(iOS)
                spaces.current?.takeShared()
                #endif
                if let space = spaces.current { space.appModel.assistant.goOnIfCut(context: space.container.mainContext) }
                Task {
                    await account.renewIfNeeded()
                    spaces.current?.sync.resume()
                    Watches.shared.wake()
                    await spaces.current?.refreshProfile(account)
                }
            case .background:
                Watches.shared.leave()
                spaces.current?.sync.pause()
                #if os(iOS)
                PhoneSearch.shared.refresh()
                spaces.current?.setDesk()
                AgentNotices.schedule()
                #endif
            default:
                break
            }
        }
        .jfFeedback(trigger: account.isSignedIn) { _, signedIn in signedIn ? .jfSuccess : nil }
    }
}

/// The account's data couldn't open (a full disk, a damaged file). Nothing is deleted: the
/// person can sign out and in again, or try another account.
private struct SpaceFailure: View {
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text("Your pages couldn't open")
                .jfText(.heading2)
                .foregroundStyle(Theme.ink)
            Text(message)
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            Button("Sign Out") { CloudAccount.shared.signOut() }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: 440, alignment: .leading)
    }
}

/// What a window opens on (Mac and iPad). The first window has none and shows the account's
/// own navigation; one opened later gets its own, starting on a page or on Projects.
struct WindowTarget: Hashable, Codable {
    var pageID: UUID?
    /// Tells two windows on Projects apart.
    var id = UUID()
}

extension FocusedValues {
    /// The navigation of the window in front, for the menu bar.
    @Entry var appModel: AppModel?
}

/// One window's screens for the open account.
private struct WindowRoot: View {
    let space: AccountSpace
    @State private var appModel: AppModel

    init(space: AccountSpace, target: WindowTarget?) {
        self.space = space
        _appModel = State(initialValue: target.map { space.makeWindowModel(opening: $0.pageID) } ?? space.appModel)
    }

    var body: some View {
        RootView()
            .environment(appModel)
            .modelContainer(space.container)
            .defaultAppStorage(space.defaults)
            .focusedSceneValue(\.appModel, appModel)
    }
}

/// Menu-bar and keyboard commands (Mac and iPad with a keyboard), for the window in front.
struct AppCommands: Commands {
    let spaces: AccountSpaces
    @FocusedValue(\.appModel) private var focusedModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        let appModel = focusedModel ?? spaces.current?.appModel
        let isOpen = appModel != nil
        CommandGroup(replacing: .newItem) {
            Button("New Project") {
                appModel?.newPageRequest += 1
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(!isOpen)
            Button("New Window") {
                openWindow(value: WindowTarget())
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            .disabled(!isOpen)
            Button("Open Page in New Window") {
                if let id = appModel?.visiblePageID { openWindow(value: WindowTarget(pageID: id)) }
            }
            .keyboardShortcut("o", modifiers: [.command, .option])
            .disabled(appModel?.visiblePageID == nil)
        }
        SidebarCommands()
        CommandMenu("Go") {
            Button("Quick Open…") {
                appModel?.isQuickOpenPresented = true
            }
            .keyboardShortcut("k", modifiers: .command)
            .disabled(!isOpen)
            Divider()
            Button("Back") { appModel?.goBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(appModel?.canGoBack != true)
            Button("Forward") { appModel?.goForward() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(appModel?.canGoForward != true)
            Divider()
            Button("Projects") { appModel?.go(to: .library) }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(!isOpen)
            Button("Calendar") { appModel?.go(to: .calendar) }
                .keyboardShortcut("2", modifiers: .command)
                .disabled(!isOpen)
            Button("Agents") { appModel?.toggleJot() }
                .keyboardShortcut("j", modifiers: .command)
                .disabled(!isOpen)
            Button("Trash") { appModel?.go(to: .trash) }
                .keyboardShortcut("3", modifiers: .command)
                .disabled(!isOpen)
        }
    }
}
