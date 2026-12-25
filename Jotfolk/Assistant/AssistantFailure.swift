import Foundation
import JotfolkCore

/// Why an answer failed, worded for the person.
nonisolated enum AssistantFailure: LocalizedError, Equatable {
    /// The answer came back with nothing in it.
    case empty
    /// The model answered twice in a script the person doesn't use.
    case wrongLanguage
    case offline
    /// Today's allowance is used up.
    case allowanceUsed
    /// The limit the person gave it for a day is reached.
    case limitReached
    /// Jotfolk's server, or the AI service behind it, is busy or down.
    case unavailable
    /// The conversation is longer than the server takes.
    case tooLong
    /// Anything else the server said.
    case server(String)

    var errorDescription: String? {
        switch self {
        case .empty:
            String(localized: "The answer came back empty. Try again.")
        case .wrongLanguage:
            String(localized: "The answer came in another language. Try again.")
        case .offline:
            String(localized: "The assistant needs an internet connection.")
        case .allowanceUsed:
            String(localized: "You've used today's assistant allowance. It renews at \(Self.nextUTCMidnight).")
        case .limitReached:
            String(localized: "This agent has reached its limit for today. Raise it in its details, or wait until tomorrow.")
        case .unavailable:
            String(localized: "The assistant isn't available right now. Try again in a minute.")
        case .tooLong:
            String(localized: "This is too much at once. Ask for it in parts.")
        case .server(let message):
            message
        }
    }

    /// The next 00:00 UTC, when the allowance renews, in the person's own time.
    private static var nextUTCMidnight: String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let next = utc.nextDate(after: .now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) ?? .now
        return next.formatted(date: .omitted, time: .shortened)
    }

    /// A bad moment of the network or the service: worth trying again.
    var isPassing: Bool { self == .offline || self == .unavailable || self == .empty }

    /// True when the model refused the thinking settings (some models can't think).
    var isAboutThinking: Bool {
        guard case .server(let message) = self else { return false }
        return message.localizedCaseInsensitiveContains("think") || message.localizedCaseInsensitiveContains("reasoning")
            || message.localizedCaseInsensitiveContains("chat_template")
    }

    /// Reads the server's error answer into a failure. The server names its own cases; a
    /// request the model refused comes through with the service's own message.
    static func from(status: Int, data: Data) -> AssistantFailure {
        let json = try? JSONValue(data: data)
        switch json?["error"]?["status"]?.stringValue {
        case "JOT_DAILY_LIMIT": return .allowanceUsed
        case "JOT_NOT_CONFIGURED", "JOT_UNAVAILABLE", "RESOURCE_EXHAUSTED", "UNAUTHENTICATED": return .unavailable
        default: break
        }
        switch status {
        case 413: return .tooLong
        case 401, 403, 429, 500...: return .unavailable
        default: return .server(message(in: json) ?? "HTTP \(status)")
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
