import Foundation

/// Builds one model turn from the pieces a streaming answer arrives in.
///
/// Gemini streams a reply as many small parts: bits of text, thought summaries, whole function
/// calls, and thought signatures (sometimes on a part with no text at the end). Joining them
/// back into one turn keeps the history short and sends every signature back with the text it
/// belongs to.
public struct StreamedTurn: Sendable, Equatable {
    public private(set) var parts: [JSONValue] = []

    public init() {}

    /// The turn as it goes back to the API.
    public var content: JSONValue {
        ["role": "model", "parts": .array(parts)]
    }

    /// The answer's text so far, without thought summaries.
    public var text: String {
        parts.filter { !Self.isThought($0) }.compactMap { $0["text"]?.stringValue }.joined()
    }

    public var functionCalls: [JSONValue] {
        parts.compactMap { $0["functionCall"] }
    }

    public mutating func add(_ part: JSONValue) {
        guard case .object(var incoming) = part else { return }
        // Function calls and reasoning blocks (OpenRouter) stay whole parts of their own.
        if incoming["functionCall"] != nil || incoming["reasoningDetails"] != nil {
            parts.append(part)
            return
        }
        let text = incoming["text"]?.stringValue ?? ""
        let signature = incoming["thoughtSignature"]

        if let last = parts.last, case .object(var previous) = last,
           previous["functionCall"] == nil, previous["text"] != nil, previous["thoughtSignature"] == nil,
           Self.isThought(last) == Self.isThought(part) || text.isEmpty {
            if !text.isEmpty {
                previous["text"] = .string((previous["text"]?.stringValue ?? "") + text)
            }
            if let signature { previous["thoughtSignature"] = signature }
            parts[parts.count - 1] = .object(previous)
            return
        }
        if text.isEmpty, signature == nil { return }
        if incoming["text"] == nil { incoming["text"] = "" }
        parts.append(.object(incoming))
    }

    static func isThought(_ part: JSONValue) -> Bool {
        part["thought"]?.boolValue == true
    }

    /// The title of a thought summary: its first bold line ("**Finding the exam**"), or its
    /// first line.
    public static func headline(ofThought text: String) -> String? {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = lines.last(where: { $0.hasPrefix("**") && $0.hasSuffix("**") && $0.count > 4 }) ?? lines.first, !first.isEmpty else {
            return nil
        }
        return first.trimmingCharacters(in: CharacterSet(charactersIn: "*")).trimmingCharacters(in: .whitespaces)
    }

    /// What the model is thinking about right now, for the Thinking step while thoughts stream
    /// in. A bold headline when there is one (Gemini's summaries); otherwise the latest complete
    /// sentence of the raw reasoning (Groq), so the line moves along with the thinking.
    public static func latestThought(_ text: String) -> String? {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        if let bold = lines.last(where: { $0.hasPrefix("**") && $0.hasSuffix("**") && $0.count > 4 }) {
            return bold.trimmingCharacters(in: CharacterSet(charactersIn: "*")).trimmingCharacters(in: .whitespaces)
        }
        let terminators = CharacterSet(charactersIn: ".!?\n")
        let sentences = text.components(separatedBy: terminators)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let last = sentences.last else { return nil }
        let endsComplete = text.trimmingCharacters(in: .whitespaces).last.map { "!?.\n".contains($0) } ?? false
        var sentence = endsComplete || sentences.count == 1 ? last : sentences[sentences.count - 2]
        sentence = sentence.trimmingCharacters(in: CharacterSet(charactersIn: "*#-•").union(.whitespaces))
        if sentence.count > 90 { sentence = String(sentence.prefix(89)) + "…" }
        return sentence.isEmpty ? nil : sentence
    }
}
