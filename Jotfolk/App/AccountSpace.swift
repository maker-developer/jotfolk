import Foundation
import Observation
import SwiftData
import JotfolkCore
import JotfolkData

/// Everything one account keeps on this device: its pages, Jot's conversations and token
/// counter, its own templates, what it saved in the marketplace, its name and its reminders.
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

    init(userID: String) throws {
        guard let id = UUID(uuidString: userID)?.uuidString.lowercased() else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        self.userID = userID
        let place = try AccountPlace(userID: id)
        container = try Persistence.makeContainer(url: place.storeURL)
        defaults = place.defaults
        templatesURL = place.folder.appendingPathComponent("Templates.json")

        let context = container.mainContext
        SampleContent.seedIfNeeded(in: context, defaults: defaults)
        // Undo and redo for edits made in the app (registered after seeding, so the welcome
        // pages can't be undone away).
        context.undoManager = UndoManager()
        PageRepository(context: context).purgeTrash(olderThan: 30)

        let conversations = ConversationStore(folder: place.folder.appendingPathComponent("Jot Conversations", isDirectory: true))
        appModel = AppModel(assistant: AssistantModel(store: conversations, defaults: defaults))
    }

    /// Fills the account's name from what Google or GitHub said, the first time only: the
    /// person can change it in Account, and it stays theirs.
    func adoptName(_ name: String?) {
        guard let name, !name.isEmpty, (defaults.string(forKey: AccountSpace.nameKey) ?? "").isEmpty else { return }
        defaults.set(name, forKey: AccountSpace.nameKey)
    }

    /// The name shown in Account and Home (`@AppStorage` in the account's settings).
    static let nameKey = "account.name"
}

/// Where an account's files and settings are on this device.
private struct AccountPlace {
    /// Device-wide: the account that took over the data from before accounts.
    private static let firstOwnerKey = "jotfolk.accounts.firstOwner"

    let folder: URL
    /// `nil`: SwiftData's own place for the "Jotfolk" store, as before accounts.
    let storeURL: URL?
    let defaults: UserDefaults

    init(userID: String) throws {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let device = UserDefaults.standard
        let firstOwner = device.string(forKey: Self.firstOwnerKey) ?? {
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
            guard let suite = UserDefaults(suiteName: "com.jotfolk.account.\(userID)") else {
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

    /// Opens the space of whoever is signed in, closing any other.
    func follow(_ account: CloudAccount) {
        let userID = account.isSignedIn ? account.session?.userID : nil
        if let userID, current?.userID == userID { return }
        close()
        guard let userID else { return }
        do {
            let space = try AccountSpace(userID: userID)
            space.adoptName(account.session?.displayName)
            TemplateStore.shared.use(fileURL: space.templatesURL)
            MarketplaceStore.shared.use(defaults: space.defaults)
            ReminderScheduler.shared.start(container: space.container, appModel: space.appModel)
            current = space
        } catch {
            failure = error.localizedDescription
        }
    }

    private func close() {
        failure = nil
        guard let space = current else { return }
        space.appModel.assistant.stop()
        ReminderScheduler.shared.stop()
        current = nil
    }
}
