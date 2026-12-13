import Foundation
import JotfolkCore

/// The AI service behind Jot. Jotfolk (the default) is our own server and needs nothing from
/// the person; the others use the person's own key, kept in the Keychain, and their own model.
nonisolated enum AssistantProvider: String, CaseIterable, Identifiable, Sendable {
    case jotfolk
    case gemini
    case groq
    case openRouter
    case cloudflare

    var id: String { rawValue }

    var name: String {
        switch self {
        case .jotfolk: "Jotfolk"
        case .gemini: "Gemini"
        case .groq: "Groq"
        case .openRouter: "OpenRouter"
        case .cloudflare: "Cloudflare"
        }
    }

    /// Chosen for solid tool use. Groq: GPT-OSS 120B calls tools reliably and streams its
    /// reasoning. OpenRouter: Claude Haiku 5.5 is fast, cheap and follows tools closely.
    /// Cloudflare: GLM 4.7 Flash is built for multi-turn tool calls and is one of the cheapest
    /// in Neurons, so the free daily allowance lasts longest.
    var defaultModel: String {
        switch self {
        // Jotfolk's server picks its own model: this value is never sent.
        case .jotfolk, .gemini: "gemini-3.6-flash"
        case .groq: "openai/gpt-oss-120b"
        case .openRouter: "anthropic/claude-haiku-5.5"
        case .cloudflare: "@cf/zai-org/glm-4.7-flash"
        }
    }

    /// A few models that handle Jot's tools well, offered in Jot's settings. Any other id can
    /// be typed.
    var suggestedModels: [String] {
        switch self {
        case .jotfolk: []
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
        case .cloudflare: [
            "@cf/zai-org/glm-4.7-flash",
            "@cf/openai/gpt-oss-120b",
            "@cf/meta/llama-4-scout-17b-16e-instruct",
            "@cf/google/gemma-4-26b-a4b-it",
        ]
        }
    }

    /// The Chat Completions address, for the providers that speak it. Cloudflare's includes
    /// the account ID.
    func chatEndpoint(accountID: String?) -> URL? {
        switch self {
        case .jotfolk, .gemini: return nil
        case .groq: return URL(string: "https://api.groq.com/openai/v1/chat/completions")
        case .openRouter: return URL(string: "https://openrouter.ai/api/v1/chat/completions")
        case .cloudflare:
            let id = (accountID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, id.allSatisfy(\.isHexDigit) else { return nil }
            return URL(string: "https://api.cloudflare.com/client/v4/accounts/\(id)/ai/v1/chat/completions")
        }
    }

    /// True when the person brings their own key. Jotfolk's server needs none.
    var needsKey: Bool { self != .jotfolk }

    /// True when the service needs an account ID beside its key.
    var needsAccountID: Bool { self == .cloudflare }

    /// Where its account ID is saved in the Keychain, for the services that need one.
    var accountIDKeychainAccount: String? {
        self == .cloudflare ? "cloudflare-account-id" : nil
    }

    /// Where its key is saved in the Keychain.
    var keychainAccount: String {
        switch self {
        case .jotfolk: ""
        case .gemini: "gemini-api-key"
        case .groq: "groq-api-key"
        case .openRouter: "openrouter-api-key"
        case .cloudflare: "cloudflare-api-token"
        }
    }

    /// Where a custom model id is saved. Gemini keeps the key used before Groq existed.
    var modelDefaultsKey: String {
        switch self {
        case .jotfolk: "jotfolk.assistant.model.jotfolk"
        case .gemini: "jotfolk.assistant.model"
        case .groq: "jotfolk.assistant.model.groq"
        case .openRouter: "jotfolk.assistant.model.openrouter"
        case .cloudflare: "jotfolk.assistant.model.cloudflare"
        }
    }

    /// Where its keys are made, shown in Jot's settings.
    var keysPage: String {
        switch self {
        case .jotfolk: ""
        case .gemini: "aistudio.google.com/apikey"
        case .groq: "console.groq.com/keys"
        case .openRouter: "openrouter.ai/keys"
        case .cloudflare: "dash.cloudflare.com"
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
    /// Cloudflare's free daily Neurons are used up.
    case dailyAllowanceUsed(AssistantProvider)
    /// Cloudflare needs its account ID, and it is missing or not a valid one.
    case missingAccountID(AssistantProvider)
    /// The model answered twice in a script the person doesn't use.
    case wrongLanguage(AssistantProvider)
    case offline
    /// Jotfolk's server: today's allowance is used up.
    case jotAllowanceUsed
    /// Jotfolk's server is busy or down.
    case jotUnavailable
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
        case .dailyAllowanceUsed(let provider):
            String(localized: "\(provider.name)'s free allowance for today is used up. It starts again at \(Self.nextUTCMidnight).")
        case .missingAccountID(let provider):
            String(localized: "\(provider.name) needs your account ID too. Add it in Jot's settings.")
        case .wrongLanguage(let provider):
            String(localized: "The \(provider.name) model answered in another language. Try again, or pick another model in Jot's settings.")
        case .offline:
            String(localized: "Jot needs an internet connection.")
        case .jotAllowanceUsed:
            String(localized: "You've used today's Jot allowance. It renews at \(Self.nextUTCMidnight).")
        case .jotUnavailable:
            String(localized: "Jot isn't available right now. Try again in a minute.")
        case .server(let provider, let message):
            "\(provider.name): \(message)"
        }
    }

    /// The next 00:00 UTC, when Cloudflare's free allowance resets, in the person's own time.
    private static var nextUTCMidnight: String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let next = utc.nextDate(after: .now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) ?? .now
        return next.formatted(date: .omitted, time: .shortened)
    }

    var isBadKey: Bool {
        switch self {
        case .badKey, .missingAccountID: true
        default: false
        }
    }

    /// True when the model refused the thinking settings (some models can't think).
    var isAboutThinking: Bool {
        guard case .server(_, let message) = self else { return false }
        return message.localizedCaseInsensitiveContains("think") || message.localizedCaseInsensitiveContains("reasoning")
            || message.localizedCaseInsensitiveContains("chat_template")
    }

    /// Reads an error response's body into a failure.
    static func from(status: Int, data: Data, provider: AssistantProvider) -> AssistantFailure {
        let json = try? JSONValue(data: data)
        let message = Self.message(in: json) ?? "HTTP \(status)"
        if provider == .jotfolk {
            // Jotfolk's server names its own cases; the rest are Gemini's, passed through.
            switch json?["error"]?["status"]?.stringValue {
            case "JOT_DAILY_LIMIT": return .jotAllowanceUsed
            case "JOT_NOT_CONFIGURED", "JOT_UNAVAILABLE", "RESOURCE_EXHAUSTED", "UNAUTHENTICATED": return .jotUnavailable
            default: break
            }
            switch status {
            case 413: return .server(provider, String(localized: "This conversation is too long for Jot. Start a new one."))
            case 401, 403, 429, 500...: return .jotUnavailable
            default: return .server(provider, message)
            }
        }
        if provider == .cloudflare {
            // Cloudflare answers a used-up daily allowance and a bad token in its own words.
            if message.localizedCaseInsensitiveContains("neuron") || message.localizedCaseInsensitiveContains("daily free allocation") {
                return .dailyAllowanceUsed(provider)
            }
            if message.localizedCaseInsensitiveContains("authentication error") || message.localizedCaseInsensitiveContains("invalid api token") {
                return .badKey(provider)
            }
        }
        switch status {
        case 401, 403: return .badKey(provider)
        case 400 where message.localizedCaseInsensitiveContains("api key"): return .badKey(provider)
        case 402: return .noCredits(provider, message)
        case 429: return .rateLimited(provider, message)
        default: return .server(provider, message)
        }
    }

    /// The error message in a body: `{"error": {"message"}}`, the same in a one-element array,
    /// or Cloudflare's `{"errors": [{"message"}]}`.
    static func message(in json: JSONValue?) -> String? {
        let error = json?["error"] ?? json?.arrayValue?.first?["error"]
        if let message = error?["message"]?.stringValue ?? error?.stringValue { return message }
        return json?["errors"]?.arrayValue?.first?["message"]?.stringValue
    }
}

/// The client for the chosen provider. Each streams Gemini-style parts, so Jot's loop is the
/// same for either.
nonisolated enum AssistantClient: Sendable {
    case gemini(GeminiClient)
    case chat(ChatCompletionsClient)

    init(provider: AssistantProvider, apiKey: String, accountID: String?, model: String, includeThoughts: Bool) {
        switch provider {
        case .jotfolk:
            let server = ChatCompletionsClient.JotfolkServer(
                config: .jotfolk,
                token: { renew in try await CloudAccount.shared.accessToken(force: renew) },
                onAllowance: { allowance in Task { @MainActor in CloudAccount.shared.allowance = allowance } }
            )
            self = .chat(ChatCompletionsClient(provider: .jotfolk, server: server, model: model, includeThoughts: includeThoughts))
        case .gemini:
            self = .gemini(GeminiClient(apiKey: apiKey, model: model, includeThoughts: includeThoughts))
        case .groq, .openRouter, .cloudflare:
            self = .chat(ChatCompletionsClient(provider: provider, apiKey: apiKey, accountID: accountID, model: model, includeThoughts: includeThoughts))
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
