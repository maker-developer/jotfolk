import Foundation
import Security
import JotfolkCore

/// The Jotfolk sign-in session, kept in the Keychain on this device only.
enum KeychainStore {
    /// Where older versions kept API keys for Jot.
    private static let oldAssistantService = "com.jotfolk.assistant"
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

    /// The owner's own OpenAI key, to try OpenAI's models next to Jotfolk's. On this device only.
    nonisolated private static let openAIService = "com.jotfolk.openai"

    nonisolated static func openAIKey() -> String? { value(account: "key", service: openAIService) }

    @discardableResult
    static func setOpenAIKey(_ key: String?) -> Bool { setValue(key ?? "", account: "key", service: openAIService) }

    /// Removes the API keys and account ID that older versions let people save for Jot.
    /// Jot now talks only to Jotfolk's server, which keeps its own key.
    static func removeOldAssistantKeys() {
        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: oldAssistantService,
        ] as CFDictionary)
    }

    nonisolated private static func value(account: String, service: String) -> String? {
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

    private static func setValue(_ value: String, account: String, service: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(baseQuery(account, service: service) as CFDictionary)
        guard !trimmed.isEmpty else { return true }
        var item = baseQuery(account, service: service)
        item[kSecValueData as String] = Data(trimmed.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    nonisolated private static func baseQuery(_ account: String, service: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
