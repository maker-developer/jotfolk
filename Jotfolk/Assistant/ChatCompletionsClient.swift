import Foundation
import JotfolkCore

/// Talks to an OpenAI-compatible Chat Completions API with tool calls, streaming the answer as
/// it is written: Jotfolk's own server (the default, which picks the service and holds its key)
/// or Groq, OpenRouter and Cloudflare Workers AI with the person's own key.
///
/// Jot's history stays in the Gemini format; `ChatCompletions` translates it on the way out and
/// turns the streamed chunks back into Gemini parts, so the rest of Jot doesn't change. The
/// request's token count, when the service reports it (Groq and OpenRouter do on their own),
/// comes last as a `TokenUsage` part.
nonisolated struct ChatCompletionsClient: Sendable {
    private static let offlineCodes: Set<URLError.Code> = [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost]

    /// Jotfolk's server: the session's access token (renewed when asked) and where to report
    /// what's left of today's allowance.
    struct JotfolkServer: Sendable {
        var config: CloudConfig
        var token: @Sendable (_ renew: Bool) async throws -> String
        var onAllowance: @Sendable (JotAllowance) -> Void
    }

    var provider: AssistantProvider
    var apiKey: String = ""
    /// Set for `.jotfolk`.
    var server: JotfolkServer? = nil
    /// Cloudflare's account ID, part of its address. Unused by the others.
    var accountID: String? = nil
    var model: String
    /// Stream the model's reasoning, shown as Jot's "Thinking" step.
    var includeThoughts = true

    func stream(system: String, contents: [JSONValue], tools: JSONValue) -> AsyncThrowingStream<JSONValue, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = try await makeRequest(system: system, contents: contents, tools: tools, renewToken: false)
                    var (bytes, response) = try await URLSession.shared.bytes(for: request)
                    var status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if status == 401, server != nil {
                        // The session was turned down: renew it once and ask again.
                        request = try await makeRequest(system: system, contents: contents, tools: tools, renewToken: true)
                        (bytes, response) = try await URLSession.shared.bytes(for: request)
                        status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    }
                    if let server, let http = response as? HTTPURLResponse,
                       let allowance = JotAllowance(headers: http.allHeaderFields.reduce(into: [:]) { $0["\($1.key)"] = "\($1.value)" }) {
                        server.onAllowance(allowance)
                    }
                    guard (200..<300).contains(status) else {
                        var data = Data()
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count > 64_000 { break }
                        }
                        throw AssistantFailure.from(status: status, data: data, provider: provider)
                    }

                    var reader = ChatCompletions.Reader()
                    var sawPart = false
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard !payload.isEmpty, let json = try? JSONValue(data: Data(payload.utf8)) else { continue }
                        if (json["error"] ?? .null) != .null || json["errors"]?.arrayValue?.isEmpty == false {
                            throw AssistantFailure.from(status: 500, data: Data(payload.utf8), provider: provider)
                        }
                        for part in reader.read(json) {
                            sawPart = true
                            continuation.yield(part)
                        }
                    }
                    for part in reader.flush() {
                        sawPart = true
                        continuation.yield(part)
                    }
                    guard sawPart else { throw AssistantFailure.empty(provider) }
                    if let usage = reader.usage { continuation.yield(usage.part) }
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
        let typed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = typed.isEmpty ? provider.defaultModel : typed
        var body: [String: JSONValue] = [
            "model": .string(name),
            "messages": .array(ChatCompletions.messages(system: system, contents: contents)),
            "tools": ChatCompletions.tools(tools),
            "tool_choice": "auto",
            "stream": true,
            // A ceiling well above any real answer of Jot's (reasoning included), so a model
            // that starts looping can't stream on without end.
            "max_tokens": 4096,
        ]
        switch provider {
        case .jotfolk:
            // The server picks the model and the settings that suit it; the app only says
            // whether it wants thinking (off after a model refused the setting).
            body["model"] = nil
            body["jot_thoughts"] = .bool(includeThoughts)
        case .openRouter:
            // One setting for every model; models that can't reason ignore it.
            if includeThoughts { body["reasoning"] = ["effort": "low"] }
            // The token count in the last chunk, for Jot's usage counter.
            body["usage"] = ["include": true]
        case .cloudflare:
            // The small free models here can fall into loops (the same emoji or line over and
            // over): a cooler temperature and a light penalty on repeats keep them on track.
            body["temperature"] = .number(0.6)
            body["frequency_penalty"] = .number(0.3)
            // Workers AI streams the reasoning of models that think (GLM, GPT-OSS) on its own;
            // a short effort keeps answers quick and saves the free daily Neurons.
            if name.contains("gpt-oss") { body["reasoning_effort"] = "low" }
            // GLM thinks by default here, and its thinking leaked into the answer as rambling
            // notes, half in English. Jot's answers are short; it does better without it. Sent
            // only on the first try: if the server refuses the setting, Jot asks again with
            // includeThoughts off, and then without it.
            if name.contains("glm"), includeThoughts { body["chat_template_kwargs"] = ["enable_thinking": false] }
        default:
            // On Groq, GPT-OSS models take include_reasoning; other reasoning models take
            // reasoning_format.
            if name.hasPrefix("openai/gpt-oss") {
                body["include_reasoning"] = .bool(includeThoughts)
                body["reasoning_effort"] = "low"
            } else if includeThoughts {
                body["reasoning_format"] = "parsed"
            }
        }
        guard let endpoint = server?.config.jotEndpoint ?? provider.chatEndpoint(accountID: accountID) else {
            if provider.needsAccountID { throw AssistantFailure.missingAccountID(provider) }
            throw AssistantFailure.server(provider, "No endpoint.")
        }
        var request = URLRequest(url: endpoint, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let server {
            request.setValue(server.config.publishableKey, forHTTPHeaderField: "apikey")
            let accessToken = try await server.token(renewToken)
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        } else {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if provider == .openRouter {
            // Names the app in OpenRouter's activity page.
            request.setValue("Jotfolk", forHTTPHeaderField: "X-Title")
        }
        request.httpBody = try JSONValue.object(body).data()
        return request
    }
}
