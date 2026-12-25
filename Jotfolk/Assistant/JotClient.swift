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
    /// Somebody waits on the phone: it thinks less and answers sooner.
    var isOnCall = false
    /// The client for this app: the server in `CloudConfig.jotfolk`, with the signed-in session.
    static func live(includeThoughts: Bool) -> JotClient {
        JotClient(
            config: .jotfolk,
            token: { renew in try await CloudAccount.shared.accessToken(force: renew) },
            onAllowance: { allowance in Task { @MainActor in CloudAccount.shared.allowance = allowance } },
            includeThoughts: includeThoughts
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
                        if let last = contents.last, let data = try? last.data() { print("SCRIPT \(String(decoding: data, as: UTF8.self).prefix(900))") }
                        try await Task.sleep(for: .milliseconds(900))
                        await MainActor.run { JotScript.told = contents.compactMap { try? $0.data() }.map { String(decoding: $0, as: UTF8.self) }.joined() }
                        // The brief of an old thread isn't one of the script's turns.
                        for part in system.contains("a helper of Jot") ? await JotScript.named(JotScript.helper(contents), of: system) : tools.arrayValue?.isEmpty == true ? [["text": "Hablaron de un curso de fotografía."]] : await JotScript.named(JotScript.next()) {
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
                    // The photos it has to look at are given it from the account: they have to be there.
                    try await ChatFiles.shared.ready(ChatCompletions.photos(in: contents).map { ($0.id, $0.hash) })
                    var request = try await makeRequest(system: system, contents: contents, tools: tools, maxTokens: maxTokens, renewToken: false)
                    var (bytes, response) = try await URLSession.shared.bytes(for: request)
                    var status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if status == 401 {
                        // The session was turned down: renew it once and ask again.
                        request = try await makeRequest(system: system, contents: contents, tools: tools, maxTokens: maxTokens, renewToken: true)
                        (bytes, response) = try await URLSession.shared.bytes(for: request)
                        status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    }
                    if let http = response as? HTTPURLResponse,
                       let allowance = JotAllowance(headers: http.allHeaderFields.reduce(into: [:]) { $0["\($1.key)"] = "\($1.value)" }) {
                        onAllowance(allowance)
                    }
                    guard (200..<300).contains(status) else {
                        var data = Data()
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count > 64_000 { break }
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
                } catch SyncFailure.offline {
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
        // The server picks the model and the settings that suit it; the app only says whether
        // it wants thinking (off after a model refused the setting).
        var body: [String: JSONValue] = [
            "messages": .array(ChatCompletions.messages(system: system, contents: contents)),
            // A ceiling above any real answer of Jot's (reasoning included), so a model that
            // starts looping can't stream on without end. The server caps it too.
            "max_tokens": .number(Double(maxTokens)),
            "jot_thoughts": .bool(includeThoughts),
            "jot_manual": .bool(withManual),
            "jot_call": .bool(isOnCall),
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
