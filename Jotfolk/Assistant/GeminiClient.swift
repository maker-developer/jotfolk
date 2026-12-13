import Foundation
import JotfolkCore

/// Talks to the Gemini API with function calling, streaming the answer as it is written
/// (`streamGenerateContent` with server-sent events): straight to Google with the person's own
/// key, or through Jotfolk's server, which holds the key and keeps each person's allowance.
///
/// Each streamed piece is a raw `JSONValue` part (text, thought summary, function call or
/// thought signature). The caller joins them with `StreamedTurn` and sends the joined turn back
/// unchanged, which keeps the model's thought signatures intact between tool calls. The
/// request's token count comes last, as a `TokenUsage` part.
nonisolated struct GeminiClient: Sendable {
    static let defaultModel = AssistantProvider.gemini.defaultModel
    private static let offlineCodes: Set<URLError.Code> = [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost]

    /// Where requests go.
    enum Endpoint: Sendable {
        /// Google, with the person's own key.
        case google(apiKey: String)
        /// Jotfolk's server. `token` gives the session's access token (renewed when asked);
        /// `onAllowance` hears what's left of today's allowance after each request.
        case jotfolk(
            config: CloudConfig,
            token: @Sendable (_ renew: Bool) async throws -> String,
            onAllowance: @Sendable (JotAllowance) -> Void
        )
    }

    var endpoint: Endpoint
    var model: String
    /// Ask for short summaries of the model's thinking, shown as Jot's "Thinking" step.
    var includeThoughts = true

    var provider: AssistantProvider {
        if case .jotfolk = endpoint { return .jotfolk }
        return .gemini
    }

    /// Streams the model's reply to the conversation, one part at a time. Cancelling the
    /// consuming task stops the request.
    func stream(system: String, contents: [JSONValue], tools: JSONValue) -> AsyncThrowingStream<JSONValue, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = try await makeRequest(system: system, contents: contents, tools: tools, renewToken: false)
                    var (bytes, response) = try await URLSession.shared.bytes(for: request)
                    var status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if status == 401, case .jotfolk = endpoint {
                        // The session was turned down: renew it once and ask again.
                        request = try await makeRequest(system: system, contents: contents, tools: tools, renewToken: true)
                        (bytes, response) = try await URLSession.shared.bytes(for: request)
                        status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    }
                    if case .jotfolk(_, _, let onAllowance) = endpoint, let http = response as? HTTPURLResponse,
                       let allowance = JotAllowance(headers: http.allHeaderFields.reduce(into: [:]) { $0["\($1.key)"] = "\($1.value)" }) {
                        onAllowance(allowance)
                    }
                    guard (200..<300).contains(status) else {
                        var data = Data()
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count > 64_000 { break }
                        }
                        throw AssistantFailure.from(status: status, data: data, provider: provider)
                    }

                    var sawPart = false
                    // Every chunk repeats the running count; the last one is the request's.
                    var usage: TokenUsage?
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        guard !payload.isEmpty, let json = try? JSONValue(data: Data(payload.utf8)) else { continue }
                        if let error = json["error"] {
                            throw AssistantFailure.server(provider, error["message"]?.stringValue ?? "?")
                        }
                        if json["promptFeedback"]?["blockReason"] != nil { throw AssistantFailure.blocked(provider) }
                        if let reported = TokenUsage(gemini: json["usageMetadata"]) { usage = reported }
                        let candidate = json["candidates"]?.arrayValue?.first
                        for part in candidate?["content"]?["parts"]?.arrayValue ?? [] {
                            sawPart = true
                            continuation.yield(part)
                        }
                        if !sawPart, candidate?["finishReason"]?.stringValue == "SAFETY" { throw AssistantFailure.blocked(provider) }
                    }
                    guard sawPart else { throw AssistantFailure.empty(provider) }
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

    private func makeRequest(system: String, contents: [JSONValue], tools: JSONValue, renewToken: Bool) async throws -> URLRequest {
        let url: URL
        switch endpoint {
        case .google:
            let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? Self.defaultModel
            guard let googleURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(name):streamGenerateContent?alt=sse") else {
                throw AssistantFailure.server(.gemini, "Invalid model name.")
            }
            url = googleURL
        case .jotfolk(let config, _, _):
            // The server picks the model.
            url = config.jotEndpoint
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
        switch endpoint {
        case .google(let apiKey):
            request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        case .jotfolk(let config, let token, _):
            request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
            let accessToken = try await token(renewToken)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONValue.object(body).data()
        return request
    }
}
