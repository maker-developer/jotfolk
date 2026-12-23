#if os(iOS)
import Foundation
import LocalAuthentication
import Observation
import Security
import JotfolkCore

/// The person's passwords, for Jot to sign in without ever knowing them.
///
/// Each password is an item of the Keychain of its own that only comes out with the person's face,
/// finger or code, asked every time. They stay on this device: they aren't in a backup, nor synced,
/// nor sent to Jotfolk's server or to any AI. What the list shows (the site and the user) is in the
/// Keychain too, apart. Everything is per Jotfolk account, and goes when the account is deleted.
@MainActor
@Observable
final class Vault {
    static let shared = Vault()

    private(set) var logins: [SavedLogin] = []
    @ObservationIgnored private var userID: String?
    /// The list couldn't be read (the device was locked): until it is, nothing is written over it.
    @ObservationIgnored private var isUnread = false

    enum Failure: LocalizedError {
        /// The device has no code, so nothing would guard what's kept.
        case noPasscode
        case refused
        case gone
        case keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .noPasscode: String(localized: "This device has no passcode. Set one in its Settings to keep passwords here.")
            case .refused: String(localized: "It wasn't opened.")
            case .gone: String(localized: "That password isn't here any more.")
            case .keychain(let status): String(localized: "The Keychain couldn't do it (\(Int(status))).")
            }
        }
    }

    private nonisolated static func service(_ userID: String) -> String { "com.jotfolk.vault." + userID.lowercased() }
    private nonisolated static func listService(_ userID: String) -> String { "com.jotfolk.vault.list." + userID.lowercased() }

    /// Follows the account that's open; `nil` when nobody is signed in.
    func use(userID: String?) {
        self.userID = userID
        logins = []
        isUnread = userID != nil
        catchUp()
    }

    /// Reads the list if it couldn't be before.
    func catchUp() {
        guard isUnread, let userID, let list = Self.list(userID) else { return }
        logins = list
        isUnread = false
    }

    /// The ones that open the site at this address, the last used first.
    func logins(for url: URL?) -> [SavedLogin] {
        catchUp()
        return logins.filter { $0.opens(url) }.sorted { ($0.usedAt ?? $0.savedAt) > ($1.usedAt ?? $1.savedAt) }
    }

    // MARK: Keeping

    /// Keeps a password, or changes the one there was for the same user on that site.
    @discardableResult
    func keep(username: String, password: String, site: String) throws -> SavedLogin {
        catchUp()
        guard let userID, !isUnread else { throw Failure.gone }
        let site = SavedLogin.clean(site)
        guard !site.isEmpty, !password.isEmpty else { throw Failure.gone }
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let old = logins.first { $0.username == username && $0.sites.contains(site) }
        // The new one is in its place before the old one goes: a failure loses nothing.
        let login = SavedLogin(username: username, sites: old?.sites ?? [site], usedAt: old?.usedAt)
        try Self.write(password, id: login.id, userID: userID)
        logins.append(login)
        logins.removeAll { $0.id == old?.id }
        saveList()
        if let old { SecItemDelete(Self.query(old.id, userID) as CFDictionary) }
        return login
    }

    /// Changes the user or the sites; the password stays where it is.
    func change(_ login: SavedLogin) {
        guard let index = logins.firstIndex(where: { $0.id == login.id }) else { return }
        logins[index] = login
        saveList()
    }

    func remove(_ login: SavedLogin) {
        guard let userID else { return }
        SecItemDelete(Self.query(login.id, userID) as CFDictionary)
        logins.removeAll { $0.id == login.id }
        saveList()
    }

    /// Everything an account kept, when it's deleted.
    nonisolated static func erase(userID: String) {
        for service in [service(userID), listService(userID)] {
            SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
        }
    }

    // MARK: Opening

    /// Brings a password out once the person has shown it's them. Nobody else asks for it: the
    /// browser, to write it on its site, and its own screen, to show it.
    func open(_ login: SavedLogin, because reason: String) async throws -> String {
        guard let userID, logins.contains(where: { $0.id == login.id }) else { throw Failure.gone }
        let context = LAContext()
        // Always a new look: one opened a moment ago doesn't open the next.
        context.touchIDAuthenticationAllowableReuseDuration = 0
        var problem: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &problem) else { throw Failure.noPasscode }
        guard (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true else { throw Failure.refused }
        defer { context.invalidate() }
        // The account can't have changed under the question.
        guard self.userID == userID else { throw Failure.refused }
        var query = Self.query(login.id, userID)
        query[kSecReturnData as String] = true
        query[kSecUseAuthenticationContext as String] = context
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, let password = String(data: data, encoding: .utf8) else {
            throw status == errSecItemNotFound ? Failure.gone : status == errSecUserCanceled || status == errSecAuthFailed ? Failure.refused : Failure.keychain(status)
        }
        if let index = logins.firstIndex(where: { $0.id == login.id }) {
            logins[index].usedAt = .now
            saveList()
        }
        return password
    }

    // MARK: The Keychain

    private nonisolated static func query(_ id: UUID, _ userID: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service(userID), kSecAttrAccount as String: id.uuidString]
    }

    private nonisolated static func write(_ password: String, id: UUID, userID: String) throws {
        guard LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { throw Failure.noPasscode }
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .userPresence, nil) else { throw Failure.keychain(errSecParam) }
        var item = query(id, userID)
        item[kSecValueData as String] = Data(password.utf8)
        item[kSecAttrAccessControl as String] = access
        item[kSecAttrSynchronizable as String] = false
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure.keychain(status) }
    }

    /// `nil` when there may be one that can't be read now.
    private nonisolated static func list(_ userID: String) -> [SavedLogin]? {
        var result: AnyObject?
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: listService(userID), kSecAttrAccount as String: "logins", kSecReturnData as String: true]
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status != errSecItemNotFound else { return [] }
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode([SavedLogin].self, from: data)
    }

    private func saveList() {
        guard let userID, !isUnread, let data = try? JSONEncoder().encode(logins) else { return }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.listService(userID), kSecAttrAccount as String: "logins"]
        let update: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            item[kSecAttrSynchronizable as String] = false
            SecItemAdd(item as CFDictionary, nil)
        }
    }
}
#endif
