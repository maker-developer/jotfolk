import Foundation
import JotfolkCore

/// The AI service behind Jot. Each has its own key in the Keychain and its own model.
nonisolated enum AssistantProvider: String, CaseIterable, Identifiable, Sendable {
    case gemini
    case groq
    case openRouter

    var id: String { rawValue }

    var name: String {
        switch self {
        case .gemini: "Gemini"
        case .groq: "Groq"
        case .openRouter: "OpenRouter"
        }
    }

    /// Chosen for solid tool use. Groq: GPT-OSS 120B calls tools reliably and streams its
    /// reasoning. OpenRouter: Claude Haiku 5.5 is fast, cheap and follows tools closely.
    var defaultModel: String {
        switch self {
        case .gemini: "gemini-3.6-flash"
        case .groq: "openai/gpt-oss-120b"
        case .openRouter: "anthropic/claude-haiku-5.5"
        }
    }

    /// A few models that handle Jot's tools well, offered in Jot's settings. Any other id can
    /// be typed.
    var suggestedModels: [String] {
        switch self {
        case .gemini: ["gemini-3.6-flash"]
        case .groq: ["openai/gpt-oss-120b", "qwen/qwen3.8-27b", "llama-3.3-70b-versatile"]
        case .openRouter: [
            "anthropic/claude-haiku-5.5",
            "openai/gpt-6-luna",
            "google/gemini-4-neon",
            "deepseek/deepseek-v4.1-flash",
            "z-ai/glm-5.3-flash",
            "meta/muse-ember-1.1:free",
        ]
        }
    }

    /// The Chat Completions address, for the providers that speak it.
    var chatEndpoint: URL? {
        switch self {
        case .gemini: nil
        case .groq: URL(string: "https://api.groq.com/openai/v1/chat/completions")
        case .openRouter: URL(string: "https://openrouter.ai/api/v1/chat/completions")
        }
    }

    /// Where its key is saved in the Keychain.
    var keychainAccount: String {
        switch self {
        case .gemini: "gemini-api-key"
        case .groq: "groq-api-key"
        case .openRouter: "openrouter-api-key"
        }
    }

    /// Where a custom model id is saved. Gemini keeps the key used before Groq existed.
    var modelDefaultsKey: String {
        switch self {
        case .gemini: "jotfolk.assistant.model"
        case .groq: "jotfolk.assistant.model.groq"
        case .openRouter: "jotfolk.assistant.model.openrouter"
        }
    }

    /// Where its keys are made, shown in Jot's settings.
    var keysPage: String {
        switch self {
        case .gemini: "aistudio.google.com/apikey"
        case .groq: "console.groq.com/keys"
        case .openRouter: "openrouter.ai/keys"
        }
    }
}

/// Why an answer failed, worded for the person.
nonisolated enum AssistantFailure: LocalizedError, Equatable {
    case badKey(AssistantProvider)
    case rateLimited(AssistantProvider, String)
    case blocked(AssistantProvider)
    case empty(AssistantProvider)
    case noCredits(AssistantProvider, String)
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
        case .noCredits(let provider, let detail):
            String(localized: "\(provider.name) says the account has no credits left for this model. Try a free model or add credits.") + (detail.isEmpty ? "" : "\n(\(detail))")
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
        case 402: return .noCredits(provider, message)
        case 429: return .rateLimited(provider, message)
        default: return .server(provider, message)
        }
    }
}

/// The client for the chosen provider. Both stream Gemini-style parts, so Jot's loop is the
/// same for either.
nonisolated enum AssistantClient: Sendable {
    case gemini(GeminiClient)
    case chat(ChatCompletionsClient)

    init(provider: AssistantProvider, apiKey: String, model: String, includeThoughts: Bool) {
        switch provider {
        case .gemini:
            self = .gemini(GeminiClient(apiKey: apiKey, model: model, includeThoughts: includeThoughts))
        case .groq, .openRouter:
            self = .chat(ChatCompletionsClient(provider: provider, apiKey: apiKey, model: model, includeThoughts: includeThoughts))
        }
    }

    var provider: AssistantProvider {
        switch self {
        case .gemini: .gemini
        case .chat(let client): client.provider
        }
    }

    var includeThoughts: Bool {
        get {
            switch self {
            case .gemini(let client): client.includeThoughts
            case .chat(let client): client.includeThoughts
            }
        }
        set {
            switch self {
            case .gemini(var client):
                client.includeThoughts = newValue
                self = .gemini(client)
            case .chat(var client):
                client.includeThoughts = newValue
                self = .chat(client)
            }
        }
    }

    func stream(system: String, contents: [JSONValue], tools: JSONValue) -> AsyncThrowingStream<JSONValue, Error> {
        switch self {
        case .gemini(let client): client.stream(system: system, contents: contents, tools: tools)
        case .chat(let client): client.stream(system: system, contents: contents, tools: tools)
        }
    }
}
