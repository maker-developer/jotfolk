import Foundation
import JotfolkCore

/// Talks to the Gemini API with function calling, streaming the answer as it is written
/// (`streamGenerateContent` with server-sent events).
///
/// Each streamed piece is a raw `JSONValue` part (text, thought summary, function call or
/// thought signature). The caller joins them with `StreamedTurn` and sends the joined turn back
/// unchanged, which keeps the model's thought signatures intact between tool calls.
nonisolated struct GeminiClient: Sendable {
    static let defaultModel = "gemini-3.6-flash"
    private static let offlineCodes: Set<URLError.Code> = [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost]

    var apiKey: String
    var model: String
    /// Ask for short summaries of the model's thinking, shown as Jot's "Thinking" step.
    var includeThoughts = true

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

        /// True when the model refused the thinking settings (some models can't think).
        var isAboutThinking: Bool {
            if case .server(let message) = self { message.localizedCaseInsensitiveContains("think") } else { false }
        }
    }

    /// Streams the model's reply to the conversation, one part at a time. Cancelling the
    /// consuming task stops the request.
    func stream(system: String, contents: [JSONValue], tools: JSONValue) -> AsyncThrowingStream<JSONValue, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let request = try makeRequest(system: system, contents: contents, tools: tools)
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard (200..<300).contains(status) else {
                        var data = Data()
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count > 64_000 { break }
                        }
                        throw Self.failure(status: status, data: data)
                    }

                    var sawPart = false
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        guard !payload.isEmpty, let json = try? JSONValue(data: Data(payload.utf8)) else { continue }
                        if let error = json["error"] {
                            throw Failure.server(error["message"]?.stringValue ?? String(localized: "Gemini sent an empty answer."))
                        }
                        if json["promptFeedback"]?["blockReason"] != nil { throw Failure.blocked }
                        let candidate = json["candidates"]?.arrayValue?.first
                        for part in candidate?["content"]?["parts"]?.arrayValue ?? [] {
                            sawPart = true
                            continuation.yield(part)
                        }
                        if !sawPart, candidate?["finishReason"]?.stringValue == "SAFETY" { throw Failure.blocked }
                    }
                    guard sawPart else { throw Failure.server(String(localized: "Gemini sent an empty answer.")) }
                    continuation.finish()
                } catch let error as URLError where Self.offlineCodes.contains(error.code) {
                    continuation.finish(throwing: Failure.offline)
                } catch let error as URLError where error.code == .cancelled {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func makeRequest(system: String, contents: [JSONValue], tools: JSONValue) throws -> URLRequest {
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? Self.defaultModel
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(name):streamGenerateContent?alt=sse") else {
            throw Failure.server("Invalid model name.")
        }
        var body: [String: JSONValue] = [
            "systemInstruction": ["parts": [["text": .string(system)]]],
            "contents": .array(contents),
            "tools": [["functionDeclarations": tools]],
        ]
        if includeThoughts {
            body["generationConfig"] = ["thinkingConfig": ["includeThoughts": true]]
        }
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONValue.object(body).data()
        return request
    }

    private static func failure(status: Int, data: Data) -> Failure {
        let json = try? JSONValue(data: data)
        // Error bodies sometimes come as a one-element array.
        let error = json?["error"] ?? json?.arrayValue?.first?["error"]
        let message = error?["message"]?.stringValue ?? "HTTP \(status)"
        switch status {
        case 401, 403: return .badKey
        case 400 where message.localizedCaseInsensitiveContains("api key"): return .badKey
        case 429: return .rateLimited
        default: return .server(message)
        }
    }
}
