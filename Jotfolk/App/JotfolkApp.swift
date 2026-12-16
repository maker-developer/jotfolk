import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

@main
struct JotfolkApp: App {
    init() {
        Sounds.prepare()
        #if os(iOS)
        // Large titles sit a little tighter, like display type. Only the text is touched, so the
        // bars keep their system glass.
        UINavigationBar.appearance().largeTitleTextAttributes = [.kern: -0.6]
        UINavigationBar.appearance().titleTextAttributes = [.kern: -0.2]
        #endif
        // Before launch finishes, so a tap on a reminder that started the app gets through,
        // and the signed-in account's space is open for it.
        ReminderScheduler.shared.prepare()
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
        WindowGroup {
            SignInGate()
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 760)
        #endif
        .commands {
            AppCommands(spaces: AccountSpaces.shared)
            PageCommands()
        }
    }
}

/// An account is required: until someone signs in on this device, the sign-in screen is all
/// the app shows. Once they do, their own space opens (see `AccountSpace`); when they sign
/// out, or another account signs in, the space closes and the right one opens.
struct SignInGate: View {
    @Environment(\.scenePhase) private var scenePhase
    // The device's appearance (Account › Settings › General), for every account on it.
    @AppStorage(Preferences.Key.appearance, store: .standard) private var appearance = Appearance.system
    private var account: CloudAccount { CloudAccount.shared }
    private var spaces: AccountSpaces { AccountSpaces.shared }

    var body: some View {
        ZStack {
            if let space = spaces.current {
                RootView()
                    .environment(space.appModel)
                    .modelContainer(space.container)
                    .defaultAppStorage(space.defaults)
                    // A new account gets fresh screens, not the last one's navigation.
                    .id(space.userID)
                    .transition(.opacity)
            } else if account.isSignedIn, let failure = spaces.failure {
                SpaceFailure(message: failure)
            } else if !account.isSignedIn {
                SignInScreen().transition(.opacity)
            }
        }
        .background(Theme.page)
        .preferredColorScheme(appearance.colorScheme)
        .animation(Theme.Motion.gentle, value: spaces.current?.userID)
        .onChange(of: account.isSignedIn ? account.session?.userID : nil) {
            spaces.follow(account)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task {
                    await account.renewIfNeeded()
                    spaces.current?.sync.resume()
                    await spaces.current?.refreshName(account)
                }
            case .background:
                spaces.current?.sync.pause()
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
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: 440, alignment: .leading)
    }
}

/// Menu-bar and keyboard commands (Mac and iPad with a keyboard), for the open account.
struct AppCommands: Commands {
    let spaces: AccountSpaces

    var body: some Commands {
        let appModel = spaces.current?.appModel
        CommandGroup(replacing: .newItem) {
            Button("New Page") {
                appModel?.newPageRequest += 1
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(appModel == nil)
            Button("Jot") {
                appModel?.toggleJot()
            }
            .keyboardShortcut("j", modifiers: .command)
            .disabled(appModel == nil)
        }
        SidebarCommands()
    }
}
