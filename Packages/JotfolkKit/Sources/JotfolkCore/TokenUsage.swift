import Foundation

/// How many tokens one or more requests used, as the AI service reports them. Output includes
/// the model's thinking, which is billed the same way.
public struct TokenUsage: Codable, Hashable, Sendable {
    public var input: Int
    public var output: Int
    /// Of what was read, what the service still had from the request before: it costs about a tenth
    /// of the rest and counts a tenth, here as on the server.
    public var remembered: Int

    public init(input: Int = 0, output: Int = 0, remembered: Int = 0) {
        self.input = input
        self.output = output
        self.remembered = min(max(remembered, 0), max(input, 0))
    }

    public init(from decoder: any Decoder) throws {
        let kept = try decoder.container(keyedBy: CodingKeys.self)
        self.init(input: try kept.decode(Int.self, forKey: .input), output: try kept.decode(Int.self, forKey: .output), remembered: try kept.decodeIfPresent(Int.self, forKey: .remembered) ?? 0)
    }

    public static let zero = TokenUsage()

    /// What it counts for: the day's limit and what's shown.
    public var total: Int { input - remembered + (remembered + 9) / 10 + output }
    /// Every one of them, to know how big the work is getting.
    public var whole: Int { input + output }
    public var isEmpty: Bool { whole == 0 }

    public static func + (lhs: TokenUsage, rhs: TokenUsage) -> TokenUsage {
        TokenUsage(input: lhs.input + rhs.input, output: lhs.output + rhs.output, remembered: lhs.remembered + rhs.remembered)
    }

    public static func += (lhs: inout TokenUsage, rhs: TokenUsage) {
        lhs = lhs + rhs
    }

    /// Gemini's `usageMetadata`.
    public init?(gemini metadata: JSONValue?) {
        guard let metadata, metadata.objectValue != nil else { return nil }
        let prompt = metadata["promptTokenCount"]?.intValue ?? 0
        let toolPrompt = metadata["toolUsePromptTokenCount"]?.intValue ?? 0
        let candidates = metadata["candidatesTokenCount"]?.intValue ?? 0
        let thoughts = metadata["thoughtsTokenCount"]?.intValue ?? 0
        var usage = TokenUsage(input: prompt + toolPrompt, output: candidates + thoughts)
        // Only a total: count it as input, so nothing is lost.
        if usage.isEmpty, let total = metadata["totalTokenCount"]?.intValue { usage.input = total }
        guard !usage.isEmpty else { return nil }
        self = usage
    }

    /// A Chat Completions `usage` object (Groq, OpenRouter, Workers AI).
    public init?(chatCompletions usage: JSONValue?) {
        guard let usage, usage.objectValue != nil else { return nil }
        let prompt = usage["prompt_tokens"]?.intValue ?? usage["input_tokens"]?.intValue ?? 0
        let completion = usage["completion_tokens"]?.intValue ?? usage["output_tokens"]?.intValue ?? 0
        var remembered = usage["prompt_tokens_details"]?["cached_tokens"]?.intValue ?? usage["input_tokens_details"]?["cached_tokens"]?.intValue ?? 0
        // Said by the server already counted.
        if let counted = usage["jot_counted_input"]?.intValue, counted < prompt { remembered = Int((Double(prompt - counted) / 0.9).rounded()) }
        var result = TokenUsage(input: prompt, output: completion, remembered: remembered)
        if result.isEmpty, let total = usage["total_tokens"]?.intValue { result.input = total }
        guard !result.isEmpty else { return nil }
        self = result
    }

    // MARK: - In the stream

    /// The usage as a stream part (`{"usage": {...}}`), so it travels with the answer's other
    /// parts. `StreamedTurn` ignores it: it never goes back to the model.
    public var part: JSONValue {
        ["usage": ["input": .number(Double(input)), "output": .number(Double(output)), "remembered": .number(Double(remembered))]]
    }

    /// The usage in a stream part, if it is one.
    public init?(part: JSONValue) {
        guard let usage = part["usage"], usage.objectValue != nil else { return nil }
        self.init(input: usage["input"]?.intValue ?? 0, output: usage["output"]?.intValue ?? 0, remembered: usage["remembered"]?.intValue ?? 0)
    }
}

/// Tokens used per day and per service, kept on the device, to see what Jot costs before
/// setting the limits of each plan. Days are kept for five weeks.
public struct UsageLedger: Codable, Equatable, Sendable {
    /// `yyyy-MM-dd` → service → usage.
    public private(set) var days: [String: [String: TokenUsage]] = [:]

    public init() {}

    public static let keptDays = 35

    public mutating func add(_ usage: TokenUsage, service: String, on day: DueDay, calendar: Calendar = .current) {
        guard !usage.isEmpty else { return }
        days[day.string, default: [:]][service, default: .zero] += usage
        let oldest = day.adding(days: -(Self.keptDays - 1), calendar: calendar).string
        days = days.filter { $0.key >= oldest }
    }

    /// Everything used on one day.
    public func total(on day: DueDay) -> TokenUsage {
        (days[day.string] ?? [:]).values.reduce(.zero, +)
    }

    /// Everything used in the `count` days that end on `day`, both ends included.
    public func total(days count: Int, endingOn day: DueDay, calendar: Calendar = .current) -> TokenUsage {
        let first = day.adding(days: -(count - 1), calendar: calendar).string
        let last = day.string
        return days.filter { $0.key >= first && $0.key <= last }
            .flatMap(\.value.values)
            .reduce(.zero, +)
    }

    /// One day's usage per service, the busiest first.
    public func services(on day: DueDay) -> [(service: String, usage: TokenUsage)] {
        (days[day.string] ?? [:])
            .map { (service: $0.key, usage: $0.value) }
            .sorted { ($0.usage.total, $1.service) > ($1.usage.total, $0.service) }
    }
}
