import Foundation
import JotfolkCore

/// Talks to the Gemini API with function calling, streaming the answer as it is written
/// (`streamGenerateContent` with server-sent events).
///
/// Each streamed piece is a raw `JSONValue` part (text, thought summary, function call or
/// thought signature). The caller joins them with `StreamedTurn` and sends the joined turn back
/// unchanged, which keeps the model's thought signatures intact between tool calls. The
/// request's token count comes last, as a `TokenUsage` part.
nonisolated struct GeminiClient: Sendable {
    static let defaultModel = AssistantProvider.gemini.defaultModel
    private static let offlineCodes: Set<URLError.Code> = [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost]

    var apiKey: String
    var model: String
    /// Ask for short summaries of the model's thinking, shown as Jot's "Thinking" step.
    var includeThoughts = true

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
                        throw AssistantFailure.from(status: status, data: data, provider: .gemini)
                    }

                    var sawPart = false
                    // Every chunk repeats the running count; the last one is the request's.
                    var usage: TokenUsage?
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        guard !payload.isEmpty, let json = try? JSONValue(data: Data(payload.utf8)) else { continue }
                        if let error = json["error"] {
                            throw AssistantFailure.server(.gemini, error["message"]?.stringValue ?? "?")
                        }
                        if json["promptFeedback"]?["blockReason"] != nil { throw AssistantFailure.blocked(.gemini) }
                        if let reported = TokenUsage(gemini: json["usageMetadata"]) { usage = reported }
                        let candidate = json["candidates"]?.arrayValue?.first
                        for part in candidate?["content"]?["parts"]?.arrayValue ?? [] {
                            sawPart = true
                            continuation.yield(part)
                        }
                        if !sawPart, candidate?["finishReason"]?.stringValue == "SAFETY" { throw AssistantFailure.blocked(.gemini) }
                    }
                    guard sawPart else { throw AssistantFailure.empty(.gemini) }
                    if let usage { continuation.yield(usage.part) }
                    continuation.finish()
                } catch let error as URLError where Self.offlineCodes.contains(error.code) {
                    continuation.finish(throwing: AssistantFailure.offline)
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
            throw AssistantFailure.server(.gemini, "Invalid model name.")
        }
        var body: [String: JSONValue] = [
            "systemInstruction": ["parts": [["text": .string(system)]]],
            "contents": .array(contents),
            "tools": [["functionDeclarations": tools]],
        ]
        // A ceiling well above any real answer (thinking included), so a looping answer ends.
        var generation: [String: JSONValue] = ["maxOutputTokens": 8192]
        if includeThoughts { generation["thinkingConfig"] = ["includeThoughts": true] }
        body["generationConfig"] = .object(generation)
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONValue.object(body).data()
        return request
    }
}
