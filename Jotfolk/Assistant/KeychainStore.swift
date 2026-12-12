import Foundation
import Security

/// Jot's API keys (Gemini, Groq, OpenRouter, Cloudflare) and Cloudflare's account ID, kept in the
/// Keychain on this device only.
///
/// This is for personal testing: the keys never go into the code, the repository or the app's
/// files. An app for real users would keep the keys on a server and talk to it instead.
enum KeychainStore {
    private static let service = "com.jotfolk.assistant"

    static func key(for provider: AssistantProvider) -> String? {
        value(account: provider.keychainAccount)
    }

    /// Saves the key, or removes it when `key` is empty. Returns whether it worked.
    @discardableResult
    static func setKey(_ key: String, for provider: AssistantProvider) -> Bool {
        setValue(key, account: provider.keychainAccount)
    }

    /// Cloudflare's account ID. Not a secret, but it names the account, so it stays beside
    /// the token rather than in the app's settings.
    static func accountID(for provider: AssistantProvider) -> String? {
        provider.accountIDKeychainAccount.flatMap(value(account:))
    }

    @discardableResult
    static func setAccountID(_ id: String, for provider: AssistantProvider) -> Bool {
        guard let account = provider.accountIDKeychainAccount else { return true }
        return setValue(id, account: account)
    }

    private static func value(account: String) -> String? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty
        else { return nil }
        return key
    }

    private static func setValue(_ value: String, account: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(baseQuery(account) as CFDictionary)
        guard !trimmed.isEmpty else { return true }
        var item = baseQuery(account)
        item[kSecValueData as String] = Data(trimmed.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
