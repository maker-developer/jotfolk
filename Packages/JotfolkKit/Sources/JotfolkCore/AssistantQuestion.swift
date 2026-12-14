import Foundation

/// A question Jot asks the person with something to tap instead of typing: a few options, or a
/// short form. It arrives as a call of the `ask_choice` or `ask_form` tool; Jot's answer waits
/// until the person replies, and the reply goes back to the model as that call's result.
///
/// Whatever the model sends is cleaned up here (empty or repeated options dropped, unknown
/// field types read as text, limits applied), so the app only ever shows a question that
/// makes sense.
public struct AssistantQuestion: Codable, Hashable, Sendable {
    public enum Style: String, Codable, Sendable {
        case choice
        case form
    }

    /// One field of a form.
    public struct Field: Codable, Hashable, Sendable, Identifiable {
        public enum Kind: String, Codable, Sendable, CaseIterable {
            case text
            case longText = "long_text"
            case number
            /// A day, as `yyyy-MM-dd`.
            case date
            /// A time of day, as 24-hour `HH:mm`.
            case time
            /// One of `options`.
            case choice
        }

        /// The key the value goes back under.
        public var id: String
        public var label: String
        public var kind: Kind
        public var options: [String]
        public var isRequired: Bool
        public var placeholder: String
        /// The value the field starts with, in the same form as its answer.
        public var initial: String

        public init(id: String, label: String, kind: Kind = .text, options: [String] = [], isRequired: Bool = false, placeholder: String = "", initial: String = "") {
            self.id = id
            self.label = label
            self.kind = kind
            self.options = options
            self.isRequired = isRequired
            self.placeholder = placeholder
            self.initial = initial
        }
    }

    public var style: Style
    /// What Jot asks, shown in the conversation.
    public var prompt: String
    /// For a choice: what can be tapped.
    public var options: [String]
    /// For a choice: several options can be picked before sending.
    public var allowsMultiple: Bool
    /// For a form: its fields, in order.
    public var fields: [Field]
    /// The send button's label, when the model gives one ("Start", "Create").
    public var submitLabel: String
    /// For a choice: a short line under an option, by the option. Optional, so questions saved
    /// before it existed still open.
    public var optionDetails: [String: String]?
    /// For a choice: the option Jot suggests, if any.
    public var recommended: String?

    public init(style: Style, prompt: String, options: [String] = [], allowsMultiple: Bool = false, fields: [Field] = [], submitLabel: String = "", optionDetails: [String: String]? = nil, recommended: String? = nil) {
        self.style = style
        self.prompt = prompt
        self.options = options
        self.allowsMultiple = allowsMultiple
        self.fields = fields
        self.submitLabel = submitLabel
        self.optionDetails = optionDetails
        self.recommended = recommended
    }

    /// The line under `option`, if Jot gave one.
    public func detail(of option: String) -> String? {
        guard let detail = optionDetails?[option], !detail.isEmpty else { return nil }
        return detail
    }

    public static let choiceTool = "ask_choice"
    public static let formTool = "ask_form"

    public static func isQuestionTool(_ name: String) -> Bool {
        name == choiceTool || name == formTool
    }

    static let maxOptions = 8
    static let maxFields = 8
    static let maxOptionLength = 80
    static let maxDetailLength = 120

    // MARK: - Reading the call

    /// The question in a tool call, or `nil` when the call can't make one (no question, no
    /// options, no fields).
    public init?(tool name: String, args: JSONValue) {
        let prompt = Self.clean(args["question"]?.stringValue ?? args["prompt"]?.stringValue)
        guard !prompt.isEmpty else { return nil }
        let submit = String(Self.clean(args["submit"]?.stringValue).prefix(24))
        switch name {
        case Self.choiceTool:
            let options = Self.options(args["options"])
            guard !options.isEmpty else { return nil }
            // Details come inside each option ({"label", "detail"}) or as a list in the same order.
            var details: [String: String] = [:]
            let listed = args["details"]?.arrayValue ?? []
            var recommended: String?
            for (index, item) in (args["options"]?.arrayValue ?? []).enumerated() {
                let label = Self.clean(item.stringValue ?? item["label"]?.stringValue ?? item["text"]?.stringValue)
                guard let option = options.first(where: { Self.key($0) == Self.key(label) }) else { continue }
                let detail = Self.clean(item["detail"]?.stringValue ?? item["description"]?.stringValue
                    ?? (index < listed.count ? listed[index].stringValue : nil))
                if !detail.isEmpty, details[option] == nil { details[option] = String(detail.prefix(Self.maxDetailLength)) }
                if item["recommended"]?.boolValue == true, recommended == nil { recommended = option }
            }
            // Named by its text, or by its place ("2").
            if recommended == nil, let text = args["recommended"]?.stringValue {
                let key = Self.key(Self.clean(text))
                recommended = options.first { Self.key($0) == key }
                    ?? Int(key).flatMap { (1...options.count).contains($0) ? options[$0 - 1] : nil }
            }
            self.init(
                style: .choice,
                prompt: prompt,
                options: options,
                allowsMultiple: args["multiple"]?.boolValue ?? false,
                submitLabel: submit,
                optionDetails: details.isEmpty ? nil : details,
                recommended: recommended
            )
        case Self.formTool:
            var fields: [Field] = []
            var usedIDs = Set<String>()
            for item in (args["fields"]?.arrayValue ?? []).prefix(Self.maxFields) {
                let label = Self.clean(item["label"]?.stringValue ?? item["name"]?.stringValue)
                guard !label.isEmpty else { continue }
                var kind = Self.kind(item["type"]?.stringValue)
                let options = Self.options(item["options"])
                if kind == .choice, options.isEmpty { kind = .text }
                var id = Self.identifier(item["id"]?.stringValue ?? label)
                if id.isEmpty { id = "field" }
                let base = id
                var suffix = 2
                while usedIDs.contains(id) {
                    id = "\(base)_\(suffix)"
                    suffix += 1
                }
                usedIDs.insert(id)
                var field = Field(
                    id: id,
                    label: label,
                    kind: kind,
                    options: kind == .choice ? options : [],
                    isRequired: item["required"]?.boolValue ?? false,
                    placeholder: Self.clean(item["placeholder"]?.stringValue)
                )
                let initial = Self.clean(item["default"]?.stringValue)
                if field.accepts(initial) { field.initial = initial }
                fields.append(field)
            }
            guard !fields.isEmpty else { return nil }
            self.init(style: .form, prompt: prompt, fields: fields, submitLabel: submit)
        default:
            return nil
        }
    }

    // MARK: - Answers

    /// The values the form starts with.
    public var initialValues: [String: String] {
        Dictionary(uniqueKeysWithValues: fields.map { ($0.id, $0.initial) })
    }

    /// Required fields still empty, and fields whose value doesn't fit (a word in a number).
    public func problems(in values: [String: String]) -> [Field] {
        fields.filter { field in
            let value = (values[field.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty { return field.isRequired }
            return !field.accepts(value)
        }
    }

    /// What goes back to the model as the tool's result.
    public func response(for answer: AssistantAnswer) -> JSONValue {
        switch answer {
        case .selected(let picked):
            let picked = picked.filter { !$0.isEmpty }
            if allowsMultiple { return ["selected": .array(picked.map { .string($0) })] }
            return ["selected": .string(picked.first ?? "")]
        case .values(let values):
            var object: [String: JSONValue] = [:]
            for field in fields {
                let value = (values[field.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty, field.accepts(value) else { continue }
                if field.kind == .number, let number = Field.number(value) {
                    object[field.id] = .number(number)
                } else {
                    object[field.id] = .string(value)
                }
            }
            return ["values": .object(object)]
        case .typed(let text):
            return [
                "reply": .string(text),
                "note": "The person wrote this instead of using the question's controls.",
            ]
        case .dismissed:
            return [
                "dismissed": true,
                "note": "The person skipped the question. Don't ask it again; go on without it or stop.",
            ]
        }
    }

    // MARK: - Declarations

    /// The tools' declarations, in the Gemini `functionDeclarations` form: the two questions and
    /// the quiz.
    public static var declarations: [JSONValue] { questionDeclarations + [StudyQuiz.declaration] }

    static let questionDeclarations: [JSONValue] = [
        [
            "name": .string(choiceTool),
            "description": "Asks the person to pick from a few short options, shown as buttons where they type. Use it when you need their choice to go on (which subject, which page, how many questions) instead of asking in text. The conversation waits for their answer, which comes back as this tool's result.",
            "parameters": [
                "type": "object",
                "properties": [
                    "question": ["type": "string", "description": "The question, short, in the person's language."],
                    "options": ["type": "array", "items": ["type": "string"], "description": "2 to 6 short options (a few words each)."],
                    "details": ["type": "array", "items": ["type": "string"], "description": "Optional: one short line under each option, in the same order, when the options need a word of explanation. Leave it out for obvious options."],
                    "recommended": ["type": "string", "description": "Optional: the exact text of the option you suggest, when one clearly suits them best."],
                    "multiple": ["type": "boolean", "description": "True if they may pick several."],
                ],
                "required": ["question", "options"],
            ],
        ],
        [
            "name": .string(formTool),
            "description": "Asks the person for a few details at once with a short form shown where they type (for example subject, date and time of an exam, or what a study plan should cover). Use it when you need two or more details to go on. The conversation waits for their answer, which comes back as this tool's result.",
            "parameters": [
                "type": "object",
                "properties": [
                    "question": ["type": "string", "description": "One short line saying what the form is for."],
                    "fields": [
                        "type": "array",
                        "description": "1 to 6 fields, in order.",
                        "items": [
                            "type": "object",
                            "properties": [
                                "id": ["type": "string", "description": "Short key for the value, like subject or exam_day."],
                                "label": ["type": "string"],
                                "type": ["type": "string", "enum": ["text", "long_text", "number", "date", "time", "choice"]],
                                "options": ["type": "array", "items": ["type": "string"], "description": "For choice."],
                                "required": ["type": "boolean"],
                                "placeholder": ["type": "string"],
                                "default": ["type": "string", "description": "Starting value: yyyy-MM-dd for date, HH:mm for time."],
                            ],
                            "required": ["label", "type"],
                        ],
                    ],
                    "submit": ["type": "string", "description": "Optional label for the send button, one or two words."],
                ],
                "required": ["question", "fields"],
            ],
        ],
    ]

    // MARK: - Helpers

    private static func clean(_ text: String?) -> String {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// An option as compared with the others: without case or accents.
    private static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }

    /// Options as plain strings: trimmed, without empties or repeats (case and accents aside),
    /// at most eight.
    private static func options(_ value: JSONValue?) -> [String] {
        var seen = Set<String>()
        var options: [String] = []
        for item in value?.arrayValue ?? [] {
            let text = clean(item.stringValue ?? item["label"]?.stringValue ?? item["text"]?.stringValue)
            let key = key(text)
            guard !text.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            options.append(String(text.prefix(maxOptionLength)))
            if options.count == maxOptions { break }
        }
        return options
    }

    /// A field type from the words models use for it.
    private static func kind(_ name: String?) -> Field.Kind {
        switch (name ?? "").lowercased() {
        case "long_text", "longtext", "textarea", "paragraph", "multiline": .longText
        case "number", "integer", "int", "float", "decimal": .number
        case "date", "day": .date
        case "time": .time
        case "choice", "select", "enum", "option", "options", "radio": .choice
        default: .text
        }
    }

    /// `exam_day` from "Exam day", for a value's key.
    private static func identifier(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        var result = ""
        for character in folded {
            if character.isLetter || character.isNumber {
                result.append(character)
            } else if !result.isEmpty, result.last != "_" {
                result.append("_")
            }
        }
        while result.hasSuffix("_") { result.removeLast() }
        return String(result.prefix(32))
    }
}

extension AssistantQuestion.Field {
    /// True when `value` fits the field: a number, a valid day or time, one of the options.
    /// An empty value always fits (required is checked apart).
    public func accepts(_ value: String) -> Bool {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return true }
        switch kind {
        case .text, .longText: return true
        case .number: return Self.number(value) != nil
        case .date: return DueDay(string: value) != nil
        case .time: return ReminderTime(string: value) != nil
        case .choice: return options.contains(value)
        }
    }

    /// A number typed with a dot or a comma.
    static func number(_ value: String) -> Double? {
        Double(value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }
}

/// How the person answered one of Jot's questions.
public enum AssistantAnswer: Hashable, Sendable {
    /// The options tapped.
    case selected([String])
    /// A form's values by field id, in the forms the fields use.
    case values([String: String])
    /// Words typed in the field instead.
    case typed(String)
    /// Skipped.
    case dismissed
}
