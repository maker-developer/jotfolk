import Foundation
import Security
import JotfolkCore

/// Jot's own API keys (Gemini, Groq, OpenRouter, Cloudflare), Cloudflare's account ID and the
/// Jotfolk sign-in session, kept in the Keychain on this device only.
///
/// Personal keys are optional, for people who'd rather use their own account with a service:
/// they never go into the code, the repository or the app's files. By default Jot talks to
/// Jotfolk's server, which keeps its key there.
enum KeychainStore {
    private static let service = "com.jotfolk.assistant"
    private static let cloudService = "com.jotfolk.cloud"
    private static let sessionAccount = "session"

    /// The Jotfolk session, if there is one.
    static func cloudSession() -> CloudSession? {
        guard let text = value(account: sessionAccount, service: cloudService) else { return nil }
        return try? JSONDecoder().decode(CloudSession.self, from: Data(text.utf8))
    }

    /// Saves the session, or removes it when `nil`.
    @discardableResult
    static func setCloudSession(_ session: CloudSession?) -> Bool {
        guard let session, let data = try? JSONEncoder().encode(session) else {
            return setValue("", account: sessionAccount, service: cloudService)
        }
        return setValue(String(decoding: data, as: UTF8.self), account: sessionAccount, service: cloudService)
    }

    static func key(for provider: AssistantProvider) -> String? {
        guard provider.needsKey else { return nil }
        return value(account: provider.keychainAccount)
    }

    /// Saves the key, or removes it when `key` is empty. Returns whether it worked.
    @discardableResult
    static func setKey(_ key: String, for provider: AssistantProvider) -> Bool {
        guard provider.needsKey else { return true }
        return setValue(key, account: provider.keychainAccount)
    }

    /// Cloudflare's account ID. Not a secret, but it names the account, so it stays beside
    /// the token rather than in the app's settings.
    static func accountID(for provider: AssistantProvider) -> String? {
        provider.accountIDKeychainAccount.flatMap { value(account: $0) }
    }

    @discardableResult
    static func setAccountID(_ id: String, for provider: AssistantProvider) -> Bool {
        guard let account = provider.accountIDKeychainAccount else { return true }
        return setValue(id, account: account)
    }

    private static func value(account: String, service: String = service) -> String? {
        var query = baseQuery(account, service: service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty
        else { return nil }
        return key
    }

    private static func setValue(_ value: String, account: String, service: String = service) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(baseQuery(account, service: service) as CFDictionary)
        guard !trimmed.isEmpty else { return true }
        var item = baseQuery(account, service: service)
        item[kSecValueData as String] = Data(trimmed.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    private static func baseQuery(_ account: String, service: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
