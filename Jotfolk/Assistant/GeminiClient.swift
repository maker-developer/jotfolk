import Foundation
import JotfolkCore

/// Talks to the Gemini API (`generateContent`) with function calling.
///
/// Turns are kept as raw JSON (`JSONValue`) and sent back exactly as the API returned them,
/// which keeps the model's thought signatures intact between tool calls.
nonisolated struct GeminiClient: Sendable {
    static let defaultModel = "gemini-3.6-flash"
    private static let offlineCodes: Set<URLError.Code> = [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost]

    var apiKey: String
    var model: String

    enum Failure: LocalizedError, Equatable {
        case badKey
        case rateLimited
        case blocked
        case offline
        case server(String)

        var errorDescription: String? {
            switch self {
            case .badKey: String(localized: "Gemini didn't accept the key. Check it in Jot's settings.")
            case .rateLimited: String(localized: "Gemini is busy or the key reached its limit. Try again in a minute.")
            case .blocked: String(localized: "Gemini declined to answer that.")
            case .offline: String(localized: "Jot needs an internet connection.")
            case .server(let message): message
            }
        }
    }

    /// Sends the conversation and returns the model's reply turn (`candidates[0].content`).
    func generate(system: String, contents: [JSONValue], tools: JSONValue) async throws -> JSONValue {
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? Self.defaultModel
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(name):generateContent") else {
            throw Failure.server("Invalid model name.")
        }
        let body: JSONValue = [
            "systemInstruction": ["parts": [["text": .string(system)]]],
            "contents": .array(contents),
            "tools": [["functionDeclarations": tools]],
        ]
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try body.data()

        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch let error as URLError where Self.offlineCodes.contains(error.code) {
            throw Failure.offline
        }
        let (data, response) = result
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = try? JSONValue(data: data)

        guard (200..<300).contains(status) else {
            let message = json?["error"]?["message"]?.stringValue ?? "HTTP \(status)"
            switch status {
            case 401, 403: throw Failure.badKey
            case 400 where message.localizedCaseInsensitiveContains("api key"): throw Failure.badKey
            case 429: throw Failure.rateLimited
            default: throw Failure.server(message)
            }
        }
        guard let content = json?["candidates"]?.arrayValue?.first?["content"], content["parts"] != nil else {
            if json?["promptFeedback"]?["blockReason"] != nil { throw Failure.blocked }
            let reason = json?["candidates"]?.arrayValue?.first?["finishReason"]?.stringValue
            if reason == "SAFETY" { throw Failure.blocked }
            throw Failure.server(String(localized: "Gemini sent an empty answer."))
        }
        return content
    }
}
