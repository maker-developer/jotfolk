import Foundation
import JotfolkCore

/// The AI service behind Jot. Each has its own key in the Keychain and its own model.
nonisolated enum AssistantProvider: String, CaseIterable, Identifiable, Sendable {
    case gemini
    case groq

    var id: String { rawValue }

    var name: String {
        switch self {
        case .gemini: "Gemini"
        case .groq: "Groq"
        }
    }

    /// Chosen for solid tool use: Groq's GPT-OSS 120B calls tools reliably and streams its
    /// reasoning, which shows as Jot's Thinking step.
    var defaultModel: String {
        switch self {
        case .gemini: "gemini-3.6-flash"
        case .groq: "openai/gpt-oss-120b"
        }
    }

    /// Where its key is saved in the Keychain.
    var keychainAccount: String {
        switch self {
        case .gemini: "gemini-api-key"
        case .groq: "groq-api-key"
        }
    }

    /// Where a custom model id is saved. Gemini keeps the key used before Groq existed.
    var modelDefaultsKey: String {
        switch self {
        case .gemini: "jotfolk.assistant.model"
        case .groq: "jotfolk.assistant.model.groq"
        }
    }

    /// Where its keys are made, shown in Jot's settings.
    var keysPage: String {
        switch self {
        case .gemini: "aistudio.google.com/apikey"
        case .groq: "console.groq.com/keys"
        }
    }
}

/// Why an answer failed, worded for the person.
nonisolated enum AssistantFailure: LocalizedError, Equatable {
    case badKey(AssistantProvider)
    case rateLimited(AssistantProvider, String)
    case blocked(AssistantProvider)
    case empty(AssistantProvider)
    case offline
    case server(AssistantProvider, String)

    var errorDescription: String? {
        switch self {
        case .badKey(let provider):
            String(localized: "\(provider.name) didn't accept the key. Check it in Jot's settings.")
        case .rateLimited(let provider, let detail):
            String(localized: "\(provider.name) is busy or the key reached its limit. Try again in a minute.") + (detail.isEmpty ? "" : "\n(\(detail))")
        case .blocked(let provider):
            String(localized: "\(provider.name) declined to answer that.")
        case .empty(let provider):
            String(localized: "\(provider.name) sent an empty answer.")
        case .offline:
            String(localized: "Jot needs an internet connection.")
        case .server(let provider, let message):
            "\(provider.name): \(message)"
        }
    }

    var isBadKey: Bool {
        if case .badKey = self { true } else { false }
    }

    /// True when the model refused the thinking settings (some models can't think).
    var isAboutThinking: Bool {
        guard case .server(_, let message) = self else { return false }
        return message.localizedCaseInsensitiveContains("think") || message.localizedCaseInsensitiveContains("reasoning")
    }

    /// Reads an error response's body into a failure.
    static func from(status: Int, data: Data, provider: AssistantProvider) -> AssistantFailure {
        let json = try? JSONValue(data: data)
        // Error bodies sometimes come as a one-element array.
        let error = json?["error"] ?? json?.arrayValue?.first?["error"]
        let message = error?["message"]?.stringValue ?? "HTTP \(status)"
        switch status {
        case 401, 403: return .badKey(provider)
        case 400 where message.localizedCaseInsensitiveContains("api key"): return .badKey(provider)
        case 429: return .rateLimited(provider, message)
        default: return .server(provider, message)
        }
    }
}

/// The client for the chosen provider. Both stream Gemini-style parts, so Jot's loop is the
/// same for either.
nonisolated enum AssistantClient: Sendable {
    case gemini(GeminiClient)
    case groq(GroqClient)

    init(provider: AssistantProvider, apiKey: String, model: String, includeThoughts: Bool) {
        switch provider {
        case .gemini: self = .gemini(GeminiClient(apiKey: apiKey, model: model, includeThoughts: includeThoughts))
        case .groq: self = .groq(GroqClient(apiKey: apiKey, model: model, includeThoughts: includeThoughts))
        }
    }

    var provider: AssistantProvider {
        switch self {
        case .gemini: .gemini
        case .groq: .groq
        }
    }

    var includeThoughts: Bool {
        get {
            switch self {
            case .gemini(let client): client.includeThoughts
            case .groq(let client): client.includeThoughts
            }
        }
        set {
            switch self {
            case .gemini(var client):
                client.includeThoughts = newValue
                self = .gemini(client)
            case .groq(var client):
                client.includeThoughts = newValue
                self = .groq(client)
            }
        }
    }

    func stream(system: String, contents: [JSONValue], tools: JSONValue) -> AsyncThrowingStream<JSONValue, Error> {
        switch self {
        case .gemini(let client): client.stream(system: system, contents: contents, tools: tools)
        case .groq(let client): client.stream(system: system, contents: contents, tools: tools)
        }
    }
}
