import Foundation
import Security

/// Jot's API keys (Gemini, Groq, OpenRouter), kept in the Keychain on this device only.
///
/// This is for personal testing: the keys never go into the code, the repository or the app's
/// files. An app for real users would keep the keys on a server and talk to it instead.
enum KeychainStore {
    private static let service = "com.jotfolk.assistant"

    static func key(for provider: AssistantProvider) -> String? {
        var query = baseQuery(provider)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty
        else { return nil }
        return key
    }

    /// Saves the key, or removes it when `key` is empty. Returns whether it worked.
    @discardableResult
    static func setKey(_ key: String, for provider: AssistantProvider) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(baseQuery(provider) as CFDictionary)
        guard !trimmed.isEmpty else { return true }
        var item = baseQuery(provider)
        item[kSecValueData as String] = Data(trimmed.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    private static func baseQuery(_ provider: AssistantProvider) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: provider.keychainAccount,
        ]
    }
}
