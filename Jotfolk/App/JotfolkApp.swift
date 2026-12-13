import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

@main
struct JotfolkApp: App {
    private let container: ModelContainer
    @State private var appModel: AppModel

    init() {
        let appModel = AppModel()
        _appModel = State(initialValue: appModel)
        do {
            container = try Persistence.makeContainer()
        } catch {
            fatalError("Could not open the Jotfolk data store: \(error)")
        }
        SampleContent.seedIfNeeded(in: container.mainContext)
        // Undo and redo for edits made in the app (registered after seeding, so the welcome
        // pages can't be undone away).
        container.mainContext.undoManager = UndoManager()
        PageRepository(context: container.mainContext).purgeTrash(olderThan: 30)
        Sounds.prepare()
        #if os(iOS)
        // Large titles sit a little tighter, like display type. Only the text is touched, so the
        // bars keep their system glass.
        UINavigationBar.appearance().largeTitleTextAttributes = [.kern: -0.6]
        UINavigationBar.appearance().titleTextAttributes = [.kern: -0.2]
        #endif
        ReminderScheduler.shared.start(container: container, appModel: appModel)
    }

    var body: some Scene {
        WindowGroup {
            SignInGate {
                RootView()
                    .environment(appModel)
                    .environment(MarketplaceStore.shared)
            }
        }
        .modelContainer(container)
        #if os(macOS)
        .defaultSize(width: 1180, height: 760)
        #endif
        .commands {
            AppCommands(appModel: appModel)
        }
    }
}

/// An account is required: until someone signs in on this device, the sign-in screen is all
/// the app shows.
struct SignInGate<Content: View>: View {
    @ViewBuilder var content: Content
    private var account: CloudAccount { CloudAccount.shared }

    var body: some View {
        ZStack {
            if account.isSignedIn {
                content.transition(.opacity)
            } else {
                SignInScreen().transition(.opacity)
            }
        }
        .animation(Theme.Motion.gentle, value: account.isSignedIn)
        .sensoryFeedback(trigger: account.isSignedIn) { _, signedIn in signedIn ? .success : nil }
    }
}

/// Menu-bar and keyboard commands (Mac and iPad with a keyboard).
struct AppCommands: Commands {
    let appModel: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Page") {
                appModel.newPageRequest += 1
            }
            .keyboardShortcut("n", modifiers: .command)
            Button("Ask Jot") {
                appModel.isAssistantPresented.toggle()
            }
            .keyboardShortcut("j", modifiers: .command)
        }
        SidebarCommands()
    }
}
