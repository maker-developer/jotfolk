import Foundation

/// Speaks the OpenAI-style Chat Completions format (used by Groq) on behalf of a conversation
/// kept in the Gemini format.
///
/// Jot keeps one history, in Gemini's `contents` form. For a Chat Completions provider the
/// history is translated on the way out, and the streamed answer is turned back into Gemini
/// parts (text, thoughts, function calls), so the rest of Jot works the same with either.
public enum ChatCompletions {
    /// The `messages` array: the system prompt, then each turn.
    public static func messages(system: String, contents: [JSONValue]) -> [JSONValue] {
        var messages: [JSONValue] = [["role": "system", "content": .string(system)]]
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
                var message: [String: JSONValue] = ["role": "assistant"]
                if !text.isEmpty { message["content"] = .string(text) }
                if !calls.isEmpty { message["tool_calls"] = .array(calls) }
                if message.count > 1 { messages.append(.object(message)) }
            } else {
                var text = ""
                for part in parts {
                    if let response = part["functionResponse"] {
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
                if !text.isEmpty { messages.append(["role": "user", "content": .string(text)]) }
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
        public private(set) var sawContent = false

        public init() {}

        /// The parts in one chunk (`data:` payload already parsed).
        public mutating func read(_ chunk: JSONValue) -> [JSONValue] {
            var parts: [JSONValue] = []
            for choice in chunk["choices"]?.arrayValue ?? [] {
                let delta = choice["delta"] ?? [:]
                if let reasoning = delta["reasoning"]?.stringValue, !reasoning.isEmpty {
                    parts.append(["text": .string(reasoning), "thought": true])
                }
                if let text = delta["content"]?.stringValue, !text.isEmpty {
                    sawContent = true
                    parts.append(["text": .string(text)])
                }
                for call in delta["tool_calls"]?.arrayValue ?? [] {
                    let index = call["index"]?.intValue ?? 0
                    var current = calls[index] ?? (id: "", name: "", arguments: "")
                    if calls[index] == nil { order.append(index) }
                    if let id = call["id"]?.stringValue, !id.isEmpty { current.id = id }
                    if let name = call["function"]?["name"]?.stringValue { current.name += name }
                    if let arguments = call["function"]?["arguments"]?.stringValue { current.arguments += arguments }
                    calls[index] = current
                    sawContent = true
                }
                if choice["finish_reason"]?.stringValue != nil {
                    parts += flush()
                }
            }
            return parts
        }

        /// Tool calls still waiting for their end, at the end of the stream.
        public mutating func flush() -> [JSONValue] {
            defer {
                calls = [:]
                order = []
            }
            return order.compactMap { index in
                guard let call = calls[index], !call.name.isEmpty else { return nil }
                let args = (try? JSONValue(data: Data(call.arguments.utf8))) ?? [:]
                let id = call.id.isEmpty ? "call_\(index)" : call.id
                return ["functionCall": ["id": .string(id), "name": .string(call.name), "args": args]]
            }
        }
    }
}
