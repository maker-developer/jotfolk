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

    /// `name` is what Google or GitHub calls the person: it's theirs from the first page on.
    init(userID: String, name given: String? = nil) throws {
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
        Self.adoptName(given, in: defaults)
        ProfilePictureStore.shared.use(folder: place.folder, defaults: defaults)
        // The list the bell kept, from when there was one.
        try? FileManager.default.removeItem(at: place.folder.appendingPathComponent("Bell.json"))
        Crew.shared.kept.use(userID: id, defaults: defaults)
        Known.shared.kept.use(userID: id, defaults: defaults)
        Watches.shared.use(userID: id, defaults: defaults, context: container.mainContext)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-knows") { Known.shared.pretend() }
        #endif
        #if os(iOS)
        JotBrowser.shared.use(userID: id, defaults: defaults, folder: place.folder)
        #endif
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

    #if os(iOS)
    /// What the share sheet shows without opening the app: the folders, and the last pages written in.
    func setDesk() {
        let all = PageRepository(context: container.mainContext).livePages()
        // In the order they're seen in, each under the one it's in; what's inside a code project is its own.
        let folders = all.filter { page in page.isFolder && !page.ancestors.contains(where: \.isCodeProject) }
            .map { (path: ($0.ancestors.map(\.displayTitle) + [$0.displayTitle]), page: $0) }
            .sorted { one, other in
                let pair = zip(one.path, other.path).first { $0 != $1 }
                return pair.map { $0.localizedStandardCompare($1) == .orderedAscending } ?? (one.path.count < other.path.count)
            }
            .map { Inbox.Desk.Place(id: $0.page.uuid, name: $0.page.displayTitle, depth: $0.path.count - 1) }
        let written = all.filter { $0.kind == .document && !$0.isFolder && !$0.isCodeProject && $0.fileType == nil && [nil, .document, .checklist, .meeting].contains($0.madeAs) }
        Inbox.desk = Inbox.Desk(owner: userID, folders: folders, pages: written.sorted { $0.updatedAt > $1.updatedAt }.prefix(6).map { .init(id: $0.uuid, name: $0.displayTitle) })
    }

    /// What was shared from other apps since the last time.
    func takeShared() {
        Task { await appModel.takeShared(for: userID, container.mainContext) }
    }
    #endif

    /// The navigation of windows opened after the first (Mac and iPad), each its own: they
    /// share the account and Jot's conversation, not what they show.
    private let windowModels = NSHashTable<AppModel>.weakObjects()

    /// A window's own navigation, opening on a page or on Projects.
    func makeWindowModel(opening pageID: UUID?) -> AppModel {
        let model = AppModel(assistant: appModel.assistant)
        model.pendingPageID = pageID
        windowModels.add(model)
        return model
    }

    /// Every window's navigation, the first window's first.
    var allAppModels: [AppModel] { [appModel] + windowModels.allObjects }

    /// Fills an empty name with what Google or GitHub calls the person. One they wrote is theirs.
    private static func adoptName(_ name: String?, in defaults: UserDefaults) {
        guard let name, !name.isEmpty, (defaults.string(forKey: nameKey) ?? "").isEmpty else { return }
        defaults.set(name, forKey: nameKey)
    }

    /// Takes the account's name and picture as they are now, so every device shows the same.
    /// A name changed here that hasn't reached the server goes there first; a server without
    /// one gets this device's.
    func refreshProfile(_ account: CloudAccount) async {
        let isTheirs = { account.session?.userID.lowercased() == self.userID }
        guard isTheirs() else { return }
        // Someone who signed in before the app knew about pictures: their next token says it.
        if account.session?.pictureURL == nil, !defaults.bool(forKey: Self.askedPictureKey),
           (try? await account.accessToken(for: userID, force: true)) != nil {
            defaults.set(true, forKey: Self.askedPictureKey)
        }
        // Whoever is signed in can change while the server answers: from here on it's checked again.
        guard isTheirs() else { return }
        ProfilePictureStore.shared.adopt(account.session?.pictureURL)
        let here = CloudProfile.cleaned(defaults.string(forKey: Self.nameKey) ?? "")
        if defaults.bool(forKey: Self.unsentNameKey) {
            if await account.setProfileName(here) { defaults.set(false, forKey: Self.unsentNameKey) }
            return
        }
        guard let server = try? await account.profileName() as String??, isTheirs() else { return }
        if let server {
            // What was written while the server answered stands.
            guard here == CloudProfile.cleaned(defaults.string(forKey: Self.nameKey) ?? "") else { return }
            if server != here { defaults.set(server, forKey: Self.nameKey) }
        } else {
            Self.adoptName(account.session?.displayName, in: defaults)
            let name = CloudProfile.cleaned(defaults.string(forKey: Self.nameKey) ?? "")
            if !name.isEmpty { await account.setProfileName(name) }
        }
    }

    /// Sends the name just written in Account. If it can't get there, it waits for the next time
    /// the app comes to the front.
    func sendName(_ account: CloudAccount) async {
        defaults.set(true, forKey: Self.unsentNameKey)
        let name = defaults.string(forKey: Self.nameKey) ?? ""
        guard account.session?.userID.lowercased() == userID else { return }
        if await account.setProfileName(name), name == defaults.string(forKey: Self.nameKey) ?? "" {
            defaults.set(false, forKey: Self.unsentNameKey)
        }
    }

    /// What the person wants to be called: the name written in Account, not the one of whatever they sign in with.
    var personName: String { CloudProfile.cleaned(defaults.string(forKey: Self.nameKey) ?? "") }

    /// The name shown in Account (`@AppStorage` in the account's settings).
    static let nameKey = "account.name"
    private static let unsentNameKey = "account.nameUnsent"
    private static let askedPictureKey = "account.pictureAsked"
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
        #if os(iOS)
        // Its passwords and what the sites it visited left here.
        JotBrowser.erase(userID: id)
        #endif
        let files = FileManager.default
        let device = UserDefaults.standard
        if device.string(forKey: firstOwnerKey) == id {
            let names = (try? files.contentsOfDirectory(atPath: support.path)) ?? []
            for name in names where name.hasPrefix("Jotfolk.store") || name == ".Jotfolk_SUPPORT"
                || name == "Jot Conversations" || name == "Jot Thread" || name == "Templates.json" || name == historyName || name == syncStateName || name == SyncEngine.basesName
                || name == CommentStore.cacheName || name == ProfilePictureStore.fileName || name == "Bell.json" || name == "Home Pictures" || name == "Meetings" {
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
            let space = try AccountSpace(userID: userID, name: "Lucía Martín")
            if ProcessInfo.processInfo.arguments.contains("-pictureDemo") { ProfilePictureStore.shared.pretend() }
            TemplateStore.shared.use(fileURL: space.templatesURL)
            PageHistoryStore.shared.use(folder: space.historyFolder)
            ProjectHistoryStore.shared.use(folder: space.historyFolder.appendingPathComponent("projects", isDirectory: true))
            // `-notices`: with its reminders really ringing, to try them.
            if ProcessInfo.processInfo.arguments.contains("-notices") { ReminderScheduler.shared.start(container: space.container, appModel: space.appModel) }
            isScreenshotSpace = true
            current = space
            #if os(iOS)
            JotBrowser.shared.use(userID: userID, defaults: space.defaults, folder: space.historyFolder.deletingLastPathComponent())
            if ProcessInfo.processInfo.arguments.contains("-vaultDemo") {
                // Made up, for the made-up bank.
                for login in Vault.shared.logins { Vault.shared.remove(login) }
                do {
                    try Vault.shared.keep(username: "ana@correo.prueba", password: "Clave-De-Prueba-9", site: BrowserAddress.sampleScheme + "://banco.prueba")
                    try Vault.shared.keep(username: "lucia", password: "Otra-De-Prueba-4", site: "https://www.github.com/login")
                } catch { print("VAULT \(error.localizedDescription)") }
            }
            #endif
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
            let space = try AccountSpace(userID: userID, name: account.session?.displayName)
            TemplateStore.shared.use(fileURL: space.templatesURL)
            PageHistoryStore.shared.use(folder: space.historyFolder)
            ProjectHistoryStore.shared.use(folder: space.historyFolder.appendingPathComponent("projects", isDirectory: true))
            ReminderScheduler.shared.start(container: space.container, appModel: space.appModel)
            current = space
            MeetingRecorder.shared.recover(in: space.container.mainContext)
            space.sync.start()
            Task { await space.refreshProfile(account) }
            // What the server can do now: its models, and whether it draws.
            Task { await AgentModelStore.shared.load() }
            #if os(iOS)
            space.takeShared()
            // Once the screens are up.
            Task {
                try? await Task.sleep(for: .seconds(6))
                PhoneSearch.shared.refresh()
                space.setDesk()
            }
            #endif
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
        MeetingRecorder.shared.leave()
        space.appModel.assistant.stop()
        space.sync.stop()
        ReminderScheduler.shared.stop()
        PageHistoryStore.shared.use(folder: nil)
        ProjectHistoryStore.shared.use(folder: nil)
        People.currentID = nil
        ProfilePictureStore.shared.use(folder: nil, defaults: nil)
        #if os(iOS)
        JotBrowser.shared.use(userID: nil, defaults: nil, folder: nil)
        PhoneSearch.shared.forget()
        Inbox.clear()
        #endif
        PeopleDirectory.shared.forget()
        // The next account doesn't start with this one's agents, nor with its model.
        AgentsStore.shared.forget()
        Crew.shared.kept.use(userID: nil, defaults: nil)
        Known.shared.kept.use(userID: nil, defaults: nil)
        Watches.shared.use(userID: nil, defaults: nil, context: nil)
        AgentModelStore.shared.forget()
        current = nil
    }
}
