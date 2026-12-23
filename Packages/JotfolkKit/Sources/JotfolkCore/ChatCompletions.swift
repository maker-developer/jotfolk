import Foundation

/// Speaks the OpenAI-style Chat Completions format (used by Groq) on behalf of a conversation
/// kept in the Gemini format.
///
/// Jot keeps one history, in Gemini's `contents` form. For a Chat Completions provider the
/// history is translated on the way out, and the streamed answer is turned back into Gemini
/// parts (text, thoughts, function calls), so the rest of Jot works the same with either.
public enum ChatCompletions {
    /// A photo goes by what it's called in the person's files, and the server puts it in its place.
    public static let photoScheme = "jotfolk-file:"
    /// The photos of a thread the model goes on seeing: the last ones.
    public static let photosSeen = 12

    /// A photo as a part of a turn.
    public static func photo(_ document: JotDocument) -> JSONValue? {
        guard document.isSeen, let file = document.file else { return nil }
        return ["photo": ["file": .string(file), "id": .string(document.id.uuidString), "name": .string(document.name)]]
    }

    /// The last photos of a conversation, oldest first.
    public static func photos(in contents: [JSONValue]) -> [(id: UUID, hash: String, name: String)] {
        contents.flatMap { $0["parts"]?.arrayValue ?? [] }.compactMap { part in
            guard let photo = part["photo"], let hash = photo["file"]?.stringValue, let id = photo["id"]?.stringValue.flatMap(UUID.init(uuidString:)) else { return nil }
            return (id, hash, photo["name"]?.stringValue ?? "")
        }.suffix(photosSeen)
    }

    /// The `messages` array: the system prompt, then each turn.
    public static func messages(system: String, contents: [JSONValue]) -> [JSONValue] {
        var messages: [JSONValue] = [["role": "system", "content": .string(system)]]
        let seen = Set(photos(in: contents).map(\.hash))
        for turn in contents {
            let parts = turn["parts"]?.arrayValue ?? []
            if turn["role"]?.stringValue == "model" {
                let text = parts
                    .filter { $0["thought"]?.boolValue != true && $0["functionCall"] == nil }
                    .compactMap { $0["text"]?.stringValue }
                    .joined()
                let calls: [JSONValue] = parts.compactMap { part in
                    guard let call = part["functionCall"] else { return nil }
                    let arguments = (try? (call["args"] ?? [:]).data()).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                    return [
                        "id": .string(call["id"]?.stringValue ?? ""),
                        "type": "function",
                        "function": ["name": .string(call["name"]?.stringValue ?? ""), "arguments": .string(arguments)],
                    ]
                }
                // Reasoning blocks go back as they came: some models (Claude and Gemini through
                // OpenRouter) need them to carry on after a tool call.
                let details = parts.compactMap { $0["reasoningDetails"]?.arrayValue }.flatMap { $0 }
                var message: [String: JSONValue] = ["role": "assistant"]
                if !text.isEmpty { message["content"] = .string(text) }
                if !calls.isEmpty { message["tool_calls"] = .array(calls) }
                if !details.isEmpty { message["reasoning_details"] = .array(details) }
                if message.count > 1 { messages.append(.object(message)) }
            } else {
                var text = "", photos: [JSONValue] = []
                for part in parts {
                    if let photo = part["photo"] {
                        if let hash = photo["file"]?.stringValue, seen.contains(hash) {
                            photos.append(["type": "image_url", "image_url": ["url": .string(photoScheme + hash)]])
                        } else { text += (text.isEmpty ? "" : "\n") + "(A photo from before, which isn't shown any more.)" }
                    } else if let response = part["functionResponse"] {
                        let content = (try? (response["response"] ?? [:]).data()).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                        messages.append([
                            "role": "tool",
                            "tool_call_id": .string(response["id"]?.stringValue ?? ""),
                            "content": .string(content),
                        ])
                    } else if let piece = part["text"]?.stringValue {
                        text += piece
                    }
                }
                // A photo can go by itself: nothing is said for the person.
                if !photos.isEmpty { messages.append(["role": "user", "content": .array((text.isEmpty ? [] : [["type": "text", "text": .string(text)]]) + photos)]) }
                else if !text.isEmpty { messages.append(["role": "user", "content": .string(text)]) }
            }
        }
        return messages
    }

    /// The `tools` array, from Gemini function declarations (the schemas are the same).
    public static func tools(_ declarations: JSONValue) -> JSONValue {
        .array((declarations.arrayValue ?? []).map { ["type": "function", "function": $0] })
    }

    /// Reads streamed chunks and hands back Gemini parts. Text and reasoning come out as they
    /// arrive; a tool call comes out whole, once its arguments are complete.
    public struct Reader: Sendable {
        private var calls: [Int: (id: String, name: String, arguments: String)] = [:]
        private var order: [Int] = []
        private var details: [Int: [String: JSONValue]] = [:]
        private var detailOrder: [Int] = []
        public private(set) var sawContent = false
        /// The tokens the request used, from the last chunk that reports them (a final chunk
        /// with `usage`, or Groq's `x_groq.usage`).
        public private(set) var usage: TokenUsage?

        public init() {}

        /// In the arguments of a call that didn't arrive whole: it's never carried out.
        public static let cutMark = "__cut"

        /// The parts in one chunk (`data:` payload already parsed).
        public mutating func read(_ chunk: JSONValue) -> [JSONValue] {
            var parts: [JSONValue] = []
            if let reported = TokenUsage(chatCompletions: chunk["usage"]) ?? TokenUsage(chatCompletions: chunk["x_groq"]?["usage"]) {
                usage = reported
            }
            for choice in chunk["choices"]?.arrayValue ?? [] {
                let delta = choice["delta"] ?? [:]
                // `reasoning` on Groq and OpenRouter, `reasoning_content` on Workers AI and others.
                if let reasoning = (delta["reasoning"] ?? delta["reasoning_content"])?.stringValue, !reasoning.isEmpty {
                    parts.append(["text": .string(reasoning), "thought": true])
                }
                if let text = delta["content"]?.stringValue, !text.isEmpty {
                    sawContent = true
                    parts.append(["text": .string(text)])
                }
                for item in delta["reasoning_details"]?.arrayValue ?? [] {
                    guard let fields = item.objectValue else { continue }
                    let index = item["index"]?.intValue ?? detailOrder.count
                    var current = details[index] ?? [:]
                    if details[index] == nil { detailOrder.append(index) }
                    for (key, value) in fields {
                        // Streamed pieces of the same block: join the text, keep the rest.
                        if ["text", "summary", "data"].contains(key),
                           let piece = value.stringValue, let earlier = current[key]?.stringValue {
                            current[key] = .string(earlier + piece)
                        } else if value != .null {
                            current[key] = value
                        }
                    }
                    details[index] = current
                }
                for call in delta["tool_calls"]?.arrayValue ?? [] {
                    let id = call["id"]?.stringValue ?? ""
                    let index = call["index"]?.intValue ?? indexWithoutOne(for: id)
                    var current = calls[index] ?? (id: "", name: "", arguments: "")
                    if calls[index] == nil { order.append(index) }
                    if !id.isEmpty { current.id = id }
                    if let name = call["function"]?["name"]?.stringValue { current.name += name }
                    let arguments = call["function"]?["arguments"]
                    if let text = arguments?.stringValue {
                        current.arguments += text
                    } else if let arguments, arguments.objectValue != nil,
                              let data = try? arguments.data(), let text = String(data: data, encoding: .utf8) {
                        // Some servers send the arguments whole, as an object.
                        current.arguments += text
                    }
                    calls[index] = current
                    sawContent = true
                }
                if let reason = choice["finish_reason"]?.stringValue {
                    parts += flush()
                    if reason == "length" { parts.append(["cut": true]) }
                }
            }
            return parts
        }

        /// Where a tool call with no `index` goes: with the call before it, unless its id says it
        /// is a new one.
        private func indexWithoutOne(for id: String) -> Int {
            guard let last = order.last else { return 0 }
            let earlier = calls[last]?.id ?? ""
            return !id.isEmpty && !earlier.isEmpty && id != earlier ? last + 1 : last
        }

        /// Reasoning blocks and tool calls still waiting for their end.
        public mutating func flush() -> [JSONValue] {
            defer {
                calls = [:]
                order = []
                details = [:]
                detailOrder = []
            }
            var parts: [JSONValue] = []
            let blocks = detailOrder.compactMap { details[$0] }.map { JSONValue.object($0) }
            if !blocks.isEmpty { parts.append(["reasoningDetails": .array(blocks)]) }
            return parts + order.compactMap { index -> JSONValue? in
                guard let call = calls[index], !call.name.isEmpty else { return nil }
                // Half a call (it ran out of room, or the connection fell) isn't one with nothing in it.
                let args = call.arguments.isEmpty ? [:] : (try? JSONValue(data: Data(call.arguments.utf8))) ?? [Self.cutMark: true]
                let id = call.id.isEmpty ? "call_\(index)" : call.id
                return ["functionCall": ["id": .string(id), "name": .string(call.name), "args": args]]
            }
        }
    }
}
