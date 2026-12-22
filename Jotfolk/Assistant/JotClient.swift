import Foundation
import JotfolkCore

/// Talks to Jot's server on Jotfolk's own backend, streaming the answer as it is written. The
/// server checks the person's session and daily allowance, picks the AI service and model,
/// and keeps the service's key; the app only sends the conversation.
///
/// Jot's history stays in the Gemini format; `ChatCompletions` translates it on the way out
/// and turns the streamed chunks back into Gemini parts, so the rest of Jot doesn't change.
/// The request's token count comes last as a `TokenUsage` part.
nonisolated struct JotClient: Sendable {
    private static let offlineCodes: Set<URLError.Code> = [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost]

    var config: CloudConfig
    /// The session's access token; renewed when asked (after the server turned it down).
    var token: @Sendable (_ renew: Bool) async throws -> String
    /// Where to report what's left of today's allowance, read from each answer.
    var onAllowance: @Sendable (JotAllowance) -> Void
    /// Stream the model's reasoning, shown as Jot's "Thinking" step.
    var includeThoughts = true
    /// The server adds the manual of the app that the agents read too (the chat asks for it).
    var withManual = false
    /// When the owner picked an OpenAI model: straight to OpenAI with their own key, instead
    /// of Jotfolk's server.
    var openAI: (key: String, model: String)?
    /// OpenAI models are set up but their key is gone: every answer says so.
    var isMissingOpenAIKey = false

    /// The client for this app: the server in `CloudConfig.jotfolk`, with the signed-in session.
    static func live(includeThoughts: Bool) -> JotClient {
        JotClient(
            config: .jotfolk,
            token: { renew in try await CloudAccount.shared.accessToken(force: renew) },
            onAllowance: { allowance in Task { @MainActor in CloudAccount.shared.allowance = allowance } },
            includeThoughts: includeThoughts,
            openAI: AssistantModelChoice.openAIConnection,
            isMissingOpenAIKey: AssistantModelChoice.isMissingKey
        )
    }

    /// Streams one answer. Without tools the request carries none (a plain answer, like a
    /// conversation's name); `maxTokens` caps how long it can be.
    func stream(system: String, contents: [JSONValue], tools: JSONValue, maxTokens: Int = 16_000) -> AsyncThrowingStream<JSONValue, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    #if DEBUG
                    if JotScript.isOn {
                        if let last = contents.last, let data = try? last.data() { print("SCRIPT \(String(decoding: data, as: UTF8.self).prefix(330))") }
                        try await Task.sleep(for: .milliseconds(900))
                        for part in JotScript.next() {
                            // Words come a few at a time, as they do.
                            for piece in part["text"]?.stringValue?.split(separator: " ", omittingEmptySubsequences: false).map({ JSONValue.object(["text": .string($0 + " ")]) }) ?? [part] {
                                continuation.yield(piece)
                                try await Task.sleep(for: .milliseconds(38))
                            }
                        }
                        continuation.finish()
                        return
                    }
                    #endif
                    if isMissingOpenAIKey {
                        throw AssistantFailure.server(String(localized: "Your OpenAI key isn't on this device. Add it again from the model menu."))
                    }
                    var request = try await makeRequest(system: system, contents: contents, tools: tools, maxTokens: maxTokens, renewToken: false)
                    var (bytes, response) = try await URLSession.shared.bytes(for: request)
                    var status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if status == 401, openAI == nil {
                        // The session was turned down: renew it once and ask again.
                        request = try await makeRequest(system: system, contents: contents, tools: tools, maxTokens: maxTokens, renewToken: true)
                        (bytes, response) = try await URLSession.shared.bytes(for: request)
                        status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    }
                    if let http = response as? HTTPURLResponse,
                       let allowance = JotAllowance(headers: http.allHeaderFields.reduce(into: [:]) { $0["\($1.key)"] = "\($1.value)" }) {
                        onAllowance(allowance)
                    }
                    // Each model takes its own reasoning setting with tools (some only off, some only
                    // low or more): when OpenAI turns one down, ask again with what it says it takes,
                    // and remember it for that model. A model that turns down everything it asks
                    // for can't use Jot's tools here: it leaves the menu.
                    var tried: Set<String?> = [openAI.flatMap { AssistantModelChoice.reasoningEffort[$0.model] }]
                    while let openAI, !(200..<300).contains(status), tried.count <= 3 {
                        var data = Data()
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count > 64_000 { break }
                        }
                        let message = AssistantFailure.message(in: try? JSONValue(data: data)) ?? "HTTP \(status)"
                        guard status == 400, message.contains("reasoning_effort") else {
                            throw AssistantFailure.server("OpenAI: " + message)
                        }
                        guard let effort = AssistantModelChoice.effort(after: message, sent: AssistantModelChoice.reasoningEffort[openAI.model]),
                              !tried.contains(effort)
                        else {
                            AssistantModelChoice.reasoningEffort[openAI.model] = nil
                            AssistantModelChoice.dropToolless(openAI.model)
                            let name = AssistantModelChoice.displayName(openAI.model)
                            throw AssistantFailure.server(String(localized: "\(name) can't use Jot's tools yet. Pick another model."))
                        }
                        AssistantModelChoice.reasoningEffort[openAI.model] = effort
                        tried.insert(effort)
                        request = try await makeRequest(system: system, contents: contents, tools: tools, maxTokens: maxTokens, renewToken: false)
                        (bytes, response) = try await URLSession.shared.bytes(for: request)
                        status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    }
                    guard (200..<300).contains(status) else {
                        var data = Data()
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count > 64_000 { break }
                        }
                        if openAI != nil {
                            // OpenAI's own words: a wrong key, no credit, an unknown model…
                            throw AssistantFailure.server("OpenAI: " + (AssistantFailure.message(in: try? JSONValue(data: data)) ?? "HTTP \(status)"))
                        }
                        throw AssistantFailure.from(status: status, data: data)
                    }

                    var reader = ChatCompletions.Reader()
                    var sawPart = false
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if payload == "[DONE]" { break }
                        guard !payload.isEmpty, let json = try? JSONValue(data: Data(payload.utf8)) else { continue }
                        if (json["error"] ?? .null) != .null || json["errors"]?.arrayValue?.isEmpty == false {
                            if openAI != nil {
                                // OpenAI's own words, not a guess about Jotfolk's server.
                                throw AssistantFailure.server("OpenAI: " + (AssistantFailure.message(in: json) ?? payload))
                            }
                            throw AssistantFailure.from(status: 500, data: Data(payload.utf8))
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
                    guard sawPart else { throw AssistantFailure.empty }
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

    private func makeRequest(system: String, contents: [JSONValue], tools: JSONValue, maxTokens: Int, renewToken: Bool) async throws -> URLRequest {
        if let openAI {
            var body: [String: JSONValue] = [
                "model": .string(openAI.model),
                "messages": .array(ChatCompletions.messages(system: system, contents: contents)),
                "stream": true,
                "stream_options": ["include_usage": true],
                "max_completion_tokens": .number(Double(maxTokens)),
            ]
            if tools.arrayValue?.isEmpty == false {
                body["tools"] = ChatCompletions.tools(tools)
                body["tool_choice"] = "auto"
                if let effort = AssistantModelChoice.reasoningEffort[openAI.model] { body["reasoning_effort"] = .string(effort) }
            }
            var request = URLRequest(url: AssistantModelChoice.openAIChat, timeoutInterval: 120)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            request.setValue("Bearer \(openAI.key)", forHTTPHeaderField: "Authorization")
            request.httpBody = try JSONValue.object(body).data()
            return request
        }
        // The server picks the model and the settings that suit it; the app only says whether
        // it wants thinking (off after a model refused the setting).
        var body: [String: JSONValue] = [
            "messages": .array(ChatCompletions.messages(system: system, contents: contents)),
            // A ceiling above any real answer of Jot's (reasoning included), so a model that
            // starts looping can't stream on without end. The server caps it too.
            "max_tokens": .number(Double(maxTokens)),
            "jot_thoughts": .bool(includeThoughts),
            "jot_manual": .bool(withManual),
        ]
        if tools.arrayValue?.isEmpty == false {
            body["tools"] = ChatCompletions.tools(tools)
            body["tool_choice"] = "auto"
        }
        var request = URLRequest(url: config.jotEndpoint, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        let accessToken = try await token(renewToken)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONValue.object(body).data()
        return request
    }
}
