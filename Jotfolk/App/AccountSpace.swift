import Foundation
import Observation
import SwiftData
import JotfolkCore
import JotfolkData

/// Everything one account keeps on this device: its pages, Jot's conversations and token
/// counter, its own templates, its name and its reminders.
/// Each account has its own space, so signing in with another account never shows the first
/// one's notes, and signing back in finds everything where it was left.
///
/// Where it lives: the first account to sign in on a device takes over what was there before
/// accounts existed, in the places the app always used (nothing is moved, so nothing can be
/// lost on the way). Every other account gets a folder of its own under
/// Application Support/Accounts, and its own settings suite.
@MainActor
final class AccountSpace {
    let userID: String
    let container: ModelContainer
    /// The account's own settings: `@AppStorage` inside the account reads and writes here.
    let defaults: UserDefaults
    let appModel: AppModel
    /// The account's own templates file.
    let templatesURL: URL
    /// Earlier versions of the account's pages, kept on this device.
    let historyFolder: URL
    /// Keeps the pages and Jot's conversations in step with the account's other devices.
    let sync: AccountSync

    init(userID: String) throws {
        guard let id = UUID(uuidString: userID)?.uuidString.lowercased() else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        self.userID = userID
        let place = try AccountPlace(userID: id)
        container = try Persistence.makeContainer(url: place.storeURL)
        defaults = place.defaults
        templatesURL = place.folder.appendingPathComponent("Templates.json")
        historyFolder = place.folder.appendingPathComponent(AccountPlace.historyName, isDirectory: true)

        // Filters on "me" and the people picker know who is looking.
        People.currentID = id
        let context = container.mainContext
        let name = defaults.string(forKey: AccountSpace.nameKey) ?? ""
        #if DEBUG
        // `-emptyLibrary`: no sample pages, to see the empty screens.
        if !ProcessInfo.processInfo.arguments.contains("-emptyLibrary") {
            SampleContent.seedIfNeeded(in: context, defaults: defaults, me: (id, name))
        }
        #else
        SampleContent.seedIfNeeded(in: context, defaults: defaults, me: (id, name))
        #endif
        // Undo and redo for edits made in the app (registered after seeding, so the welcome
        // pages can't be undone away).
        context.undoManager = UndoManager()
        if Preferences.Account(defaults).autoEmptyTrash {
            PageRepository(context: context).purgeTrash(olderThan: Preferences.trashDays)
        }
        // Blank pages left open when the app last closed (an hour back, so one just made on
        // another device and still open there stays).
        PageRepository(context: context).removeBlankPages(createdBefore: .now.addingTimeInterval(-3600))

        let conversations = ConversationStore(folder: place.folder.appendingPathComponent("Jot Thread", isDirectory: true),
                                              old: place.folder.appendingPathComponent("Jot Conversations", isDirectory: true))
        let assistant = AssistantModel(store: conversations, defaults: defaults)
        appModel = AppModel(assistant: assistant)
        sync = AccountSync(
            userID: id,
            container: container,
            stateURL: place.folder.appendingPathComponent(AccountPlace.syncStateName),
            conversations: conversations,
            assistant: assistant
        )
        let defaults = defaults
        sync.live.name = { defaults.string(forKey: AccountSpace.nameKey) ?? "" }
        // A shared page this account loses closes before it goes from the device.
        sync.onLosingPages = { [weak self, container] roots in
            let repository = PageRepository(context: container.mainContext)
            var ids: Set<UUID> = []
            for root in roots {
                ids.insert(root)
                if let page = repository.page(with: root) { ids.formUnion(page.subtreeIDs) }
            }
            for model in self?.allAppModels ?? [] { model.leave(pageIDs: ids) }
        }
    }

    /// The navigation of windows opened after the first (Mac and iPad), each its own: they
    /// share the account and Jot's conversation, not what they show.
    private let windowModels = NSHashTable<AppModel>.weakObjects()

    /// A window's own navigation, opening on a page or on Home.
    func makeWindowModel(opening pageID: UUID?) -> AppModel {
        let model = AppModel(assistant: appModel.assistant)
        model.pendingPageID = pageID
        windowModels.add(model)
        return model
    }

    /// Every window's navigation, the first window's first.
    var allAppModels: [AppModel] { [appModel] + windowModels.allObjects }

    /// Fills the account's name from what Google or GitHub said, the first time only: the
    /// person can change it in Account, and it stays theirs.
    func adoptName(_ name: String?) {
        guard let name, !name.isEmpty, (defaults.string(forKey: AccountSpace.nameKey) ?? "").isEmpty else { return }
        defaults.set(name, forKey: AccountSpace.nameKey)
    }

    /// Takes the account's name from the server, so every device shows the same one. A
    /// server without a name gets this device's.
    func refreshName(_ account: CloudAccount) async {
        let here = CloudProfile.cleaned(defaults.string(forKey: Self.nameKey) ?? "")
        if let server = await account.profileName() {
            if server != here { defaults.set(server, forKey: Self.nameKey) }
        } else if !here.isEmpty {
            await account.setProfileName(here)
        }
    }

    /// The name shown in Account and Home (`@AppStorage` in the account's settings).
    static let nameKey = "account.name"
}

/// Where an account's files and settings are on this device.
struct AccountPlace {
    /// Device-wide: the account that took over the data from before accounts.
    private static let firstOwnerKey = "jotfolk.accounts.firstOwner"
    /// The sync's own state, in the account's folder.
    static let syncStateName = "Sync State.json"
    /// The folder of earlier page versions.
    static let historyName = "Page History"

    let folder: URL
    /// `nil`: SwiftData's own place for the "Jotfolk" store, as before accounts.
    let storeURL: URL?
    let defaults: UserDefaults

    private static func suiteName(_ userID: String) -> String { "com.jotfolk.account.\(userID)" }

    /// The screenshot space's id (debug builds): it never takes over the data from before
    /// accounts, so it can always be erased on its own.
    static let screenshotUserID = "00000000-0000-4000-8000-00000000c0de"

    /// Erases everything an account kept on this device: its pages, Jot's conversations, its
    /// templates and its settings. For the account that took over the data from before
    /// accounts, only those files and settings go; the rest of the app's folder stays.
    static func erase(userID: String) {
        guard let id = UUID(uuidString: userID)?.uuidString.lowercased(),
              let support = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        else { return }
        let files = FileManager.default
        let device = UserDefaults.standard
        if device.string(forKey: firstOwnerKey) == id {
            let names = (try? files.contentsOfDirectory(atPath: support.path)) ?? []
            for name in names where name.hasPrefix("Jotfolk.store") || name == ".Jotfolk_SUPPORT"
                || name == "Jot Conversations" || name == "Jot Thread" || name == "Templates.json" || name == historyName || name == syncStateName || name == SyncEngine.basesName
                || name == CommentStore.cacheName {
                try? files.removeItem(at: support.appendingPathComponent(name))
            }
            let accountKeys = ["account.", "jot.", "jotfolk.assistant.usage", "jotfolk.didSeedSamples"]
            for key in device.dictionaryRepresentation().keys where accountKeys.contains(where: key.hasPrefix) {
                device.removeObject(forKey: key)
            }
            // The next account to sign in starts fresh in the same place.
            device.removeObject(forKey: firstOwnerKey)
        } else {
            try? files.removeItem(at: support.appendingPathComponent("Accounts", isDirectory: true).appendingPathComponent(id, isDirectory: true))
            device.removePersistentDomain(forName: suiteName(id))
        }
    }

    init(userID: String) throws {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let device = UserDefaults.standard
        let firstOwner = device.string(forKey: Self.firstOwnerKey) ?? {
            guard userID != Self.screenshotUserID else { return "" }
            device.set(userID, forKey: Self.firstOwnerKey)
            return userID
        }()
        if firstOwner == userID {
            folder = support
            storeURL = nil
            defaults = device
        } else {
            folder = support.appendingPathComponent("Accounts", isDirectory: true).appendingPathComponent(userID, isDirectory: true)
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
            )
            storeURL = folder.appendingPathComponent("Jotfolk.store")
            guard let suite = UserDefaults(suiteName: Self.suiteName(userID)) else {
                throw CocoaError(.fileWriteUnknown)
            }
            defaults = suite
        }
    }
}

/// The account space that's open: the signed-in account's, or none on the sign-in screen.
/// Follows `CloudAccount`: when the person signs in, out, or as someone else, the old space
/// is closed (Jot stops, its reminders are taken down) before the new one opens.
@MainActor
@Observable
final class AccountSpaces {
    static let shared = AccountSpaces()

    private(set) var current: AccountSpace?
    /// Why the signed-in account's space couldn't open, if it couldn't.
    private(set) var failure: String?

    private init() {}

    #if DEBUG
    /// A space of its own with the sample pages and no account, for screenshots: it is
    /// emptied first so every run looks the same, and it never syncs.
    private(set) var isScreenshotSpace = false

    func openForScreenshots() {
        let userID = AccountPlace.screenshotUserID
        AccountPlace.erase(userID: userID)
        do {
            let space = try AccountSpace(userID: userID)
            space.adoptName("Lucía Martín")
            TemplateStore.shared.use(fileURL: space.templatesURL)
            PageHistoryStore.shared.use(folder: space.historyFolder)
            ProjectHistoryStore.shared.use(folder: space.historyFolder.appendingPathComponent("projects", isDirectory: true))
            isScreenshotSpace = true
            current = space
        } catch {
            failure = error.localizedDescription
        }
    }
    #endif

    /// Opens the space of whoever is signed in, closing any other.
    func follow(_ account: CloudAccount) {
        #if DEBUG
        if isScreenshotSpace { return }
        #endif
        let userID = account.isSignedIn ? account.session?.userID : nil
        if let userID, current?.userID == userID { return }
        close()
        guard let userID else { return }
        do {
            let space = try AccountSpace(userID: userID)
            space.adoptName(account.session?.displayName)
            TemplateStore.shared.use(fileURL: space.templatesURL)
            PageHistoryStore.shared.use(folder: space.historyFolder)
            ProjectHistoryStore.shared.use(folder: space.historyFolder.appendingPathComponent("projects", isDirectory: true))
            ReminderScheduler.shared.start(container: space.container, appModel: space.appModel)
            current = space
            space.sync.start()
            Task { await space.refreshName(account) }
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Deletes the signed-in account: on the server first (if that fails, nothing changes
    /// here), then its space closes and its data on this device is erased.
    func deleteAccount(_ account: CloudAccount) async throws {
        guard let userID = account.session?.userID else { return }
        try await account.deleteAccount()
        follow(account)
        AccountPlace.erase(userID: userID)
    }

    private func close() {
        failure = nil
        guard let space = current else { return }
        space.appModel.assistant.stop()
        space.sync.stop()
        ReminderScheduler.shared.stop()
        PageHistoryStore.shared.use(folder: nil)
        ProjectHistoryStore.shared.use(folder: nil)
        People.currentID = nil
        PeopleDirectory.shared.forget()
        current = nil
    }
}
