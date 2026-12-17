import Foundation

/// A quiz Jot builds from the person's notes and the app runs right where they type, one
/// question at a time. It arrives as a call of the `start_quiz` tool; Jot's answer waits while
/// the person studies, and the results go back to the model as that call's result.
///
/// The app checks multiple-choice and true-or-false answers on its own, at once. Short answers
/// and flashcards show the expected answer and the person says whether they had it, so every
/// question gets a result without waiting for the network; Jot then comments on the short
/// answers in its reply.
public struct StudyQuiz: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case multipleChoice = "multiple_choice"
        case trueFalse = "true_false"
        case shortAnswer = "short_answer"
        case flashcard
    }

    public struct Question: Codable, Hashable, Sendable, Identifiable {
        /// Its place in the quiz, from 1.
        public var id: Int
        public var kind: Kind
        public var prompt: String
        /// For multiple choice: the options, in the order shown.
        public var options: [String]
        /// The right option, `true` or `false`, or the expected answer.
        public var answer: String
        /// Why, shown after answering. May be empty.
        public var explanation: String
        /// The page the question comes from, to open it from the results.
        public var sourcePageID: UUID?

        public init(id: Int, kind: Kind, prompt: String, options: [String] = [], answer: String, explanation: String = "", sourcePageID: UUID? = nil) {
            self.id = id
            self.kind = kind
            self.prompt = prompt
            self.options = options
            self.answer = answer
            self.explanation = explanation
            self.sourcePageID = sourcePageID
        }

        /// True when the app can tell on its own whether an answer is right.
        public var isChecked: Bool { kind == .multipleChoice || kind == .trueFalse }

        /// Whether `given` is right, for the kinds the app checks. `nil` for the others.
        public func check(_ given: String) -> Bool? {
            switch kind {
            case .multipleChoice:
                return StudyQuiz.fold(given) == StudyQuiz.fold(answer)
            case .trueFalse:
                return StudyQuiz.truth(given) == StudyQuiz.truth(answer)
            case .shortAnswer, .flashcard:
                return nil
            }
        }
    }

    public var title: String
    public var questions: [Question]

    public init(title: String, questions: [Question]) {
        self.title = title
        self.questions = questions
    }

    public static let tool = "start_quiz"
    static let maxQuestions = 30
    static let maxOptions = 6

    // MARK: - Reading the call

    /// The quiz in a `start_quiz` call. Questions that can't be asked (no words, a right
    /// option that isn't among the options, a true-or-false without a truth value) are left
    /// out; with none left there is no quiz.
    public init?(args: JSONValue) {
        let title = Self.clean(args["title"]?.stringValue)
        let defaultSource = args["source_page"]?.stringValue.flatMap { UUID(uuidString: $0.trimmingCharacters(in: .whitespaces)) }
        var questions: [Question] = []
        for item in (args["questions"]?.arrayValue ?? []) {
            guard questions.count < Self.maxQuestions else { break }
            let prompt = Self.clean(item["question"]?.stringValue ?? item["prompt"]?.stringValue)
            var answer = Self.clean(item["answer"]?.stringValue)
            guard !prompt.isEmpty, let kind = Self.kind(item["type"]?.stringValue, hasOptions: item["options"]?.arrayValue?.isEmpty == false) else { continue }
            var options: [String] = []
            switch kind {
            case .multipleChoice:
                options = Self.options(item["options"])
                // The right option named by its letter or number ("B", "2").
                if !options.contains(where: { Self.fold($0) == Self.fold(answer) }), let index = Self.optionIndex(answer, count: options.count) {
                    answer = options[index]
                }
                guard options.count >= 2, let right = options.first(where: { Self.fold($0) == Self.fold(answer) }) else { continue }
                answer = right
                options = Self.shuffled(options, seed: prompt)
            case .trueFalse:
                guard let truth = Self.truth(answer) else { continue }
                answer = truth ? "true" : "false"
            case .shortAnswer, .flashcard:
                guard !answer.isEmpty else { continue }
            }
            let source = item["source_page"]?.stringValue.flatMap { UUID(uuidString: $0.trimmingCharacters(in: .whitespaces)) } ?? defaultSource
            questions.append(Question(
                id: questions.count + 1,
                kind: kind,
                prompt: prompt,
                options: options,
                answer: answer,
                explanation: Self.clean(item["explanation"]?.stringValue),
                sourcePageID: source
            ))
        }
        guard !questions.isEmpty else { return nil }
        self.init(title: title, questions: questions)
    }

    // MARK: - Declaration

    public static let declaration: JSONValue = [
        "name": .string(tool),
        "description": "Starts a quiz the app runs where the person types, one question at a time, to help them study. Build every question only from their notes (read them first). The conversation waits until they finish; the results come back as this tool's result. Multiple choice and true/false are checked by the app; short answers and flashcards show the expected answer and the person says if they had it.",
        "parameters": [
            "type": "object",
            "properties": [
                "title": ["type": "string", "description": "Short title, like the topic: \"Ciclo cardíaco\"."],
                "source_page": ["type": "string", "description": "Id of the page the questions come from."],
                "questions": [
                    "type": "array",
                    "description": "5 to 10 questions unless the person asks for another number (at most 30).",
                    "items": [
                        "type": "object",
                        "properties": [
                            "type": ["type": "string", "enum": ["multiple_choice", "true_false", "short_answer", "flashcard"]],
                            "question": ["type": "string"],
                            "options": ["type": "array", "items": ["type": "string"], "description": "For multiple_choice: 3 or 4 short options, one right."],
                            "answer": ["type": "string", "description": "multiple_choice: the right option's exact text. true_false: true or false. short_answer and flashcard: the expected answer, short."],
                            "explanation": ["type": "string", "description": "One short sentence on why, from the notes."],
                            "source_page": ["type": "string", "description": "Page id, if different from the quiz's."],
                        ],
                        "required": ["type", "question", "answer"],
                    ],
                ],
            ],
            "required": ["title", "questions"],
        ],
    ]

    // MARK: - Helpers

    static func clean(_ text: String?) -> String {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func fold(_ text: String) -> String {
        clean(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }

    /// A truth value from the words models and people use for it.
    public static func truth(_ text: String) -> Bool? {
        switch fold(text) {
        case "true", "verdadero", "v", "t", "si", "yes", "cierto": true
        case "false", "falso", "f", "no": false
        default: nil
        }
    }

    private static func kind(_ name: String?, hasOptions: Bool) -> Kind? {
        switch fold(name ?? "") {
        case "multiple_choice", "multiplechoice", "multiple", "choice", "test", "mcq": .multipleChoice
        case "true_false", "truefalse", "boolean", "verdadero_falso", "tf": .trueFalse
        case "short_answer", "shortanswer", "short", "open", "text": .shortAnswer
        case "flashcard", "card", "flash_card", "tarjeta": .flashcard
        case "": hasOptions ? .multipleChoice : .shortAnswer
        default: nil
        }
    }

    private static func options(_ value: JSONValue?) -> [String] {
        var seen = Set<String>()
        var options: [String] = []
        for item in value?.arrayValue ?? [] {
            var text = clean(item.stringValue ?? item["text"]?.stringValue)
            // "B) Mitral" or "B. Mitral": the letter is the app's to show.
            if text.count > 3, let first = text.first, first.isLetter, first.isUppercase,
               let second = text.dropFirst().first, second == ")" || second == ".", text.dropFirst(2).first == " " {
                text = clean(String(text.dropFirst(3)))
            }
            let key = fold(text)
            guard !text.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            options.append(String(text.prefix(140)))
            if options.count == maxOptions { break }
        }
        return options
    }

    /// "B" or "2" as the place of an option.
    private static func optionIndex(_ answer: String, count: Int) -> Int? {
        let text = fold(answer).trimmingCharacters(in: CharacterSet(charactersIn: ").:"))
        if let number = Int(text), (1...count).contains(number) { return number - 1 }
        if text.count == 1, let scalar = text.unicodeScalars.first, ("a"..."z").contains(Character(scalar)) {
            let index = Int(scalar.value) - Int(("a" as Unicode.Scalar).value)
            return index < count ? index : nil
        }
        return nil
    }

    /// The options in an order that depends only on the question, so models that always put
    /// the right one first don't give it away, and the order is the same every time it shows.
    /// A new round of `questions`, run on the device without Jot: the questions in a new order,
    /// each one's options reshuffled, numbered again from 1. The same seed gives the same round.
    public static func round(of questions: [Question], title: String, seed: UInt64) -> StudyQuiz {
        var generator = SeededGenerator(seed: seed)
        let order = questions.shuffled(using: &generator)
        let renumbered = order.enumerated().map { index, question in
            var question = question
            question.id = index + 1
            if question.kind == .multipleChoice, question.options.count > 1 {
                // A different order from the last time it showed, when there is one.
                var options = question.options
                for _ in 0..<4 where options == question.options {
                    options = question.options.shuffled(using: &generator)
                }
                question.options = options
            }
            return question
        }
        return StudyQuiz(title: title, questions: renumbered)
    }

    /// SplitMix64: small and repeatable, so a round can be rebuilt and tested.
    struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    static func shuffled(_ options: [String], seed text: String) -> [String] {
        var state: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            state = (state ^ UInt64(byte)) &* 0x100000001b3
        }
        var result = options
        guard result.count > 1 else { return result }
        for index in stride(from: result.count - 1, to: 0, by: -1) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let other = Int((state >> 33) % UInt64(index + 1))
            result.swapAt(index, other)
        }
        return result
    }
}

/// How the person answered one question.
public struct StudyAnswer: Codable, Hashable, Sendable {
    public var questionID: Int
    /// What they picked or wrote. Empty for a flashcard.
    public var given: String
    public var isCorrect: Bool

    public init(questionID: Int, given: String, isCorrect: Bool) {
        self.questionID = questionID
        self.given = given
        self.isCorrect = isCorrect
    }
}

/// How a quiz went: shown as a card in the conversation and sent back to the model.
public struct StudyResult: Codable, Hashable, Sendable {
    public var answers: [StudyAnswer]
    public var total: Int
    /// Words the person wrote to Jot instead of finishing, if they stopped that way.
    public var reply: String?

    public init(answers: [StudyAnswer], total: Int, reply: String? = nil) {
        self.answers = answers
        self.total = total
        self.reply = reply
    }

    public var correctCount: Int { answers.filter(\.isCorrect).count }
    public var answeredCount: Int { answers.count }
    public var isComplete: Bool { answers.count >= total }

    /// The questions answered wrong, in order.
    public func missed(in quiz: StudyQuiz) -> [StudyQuiz.Question] {
        let wrong = Set(answers.filter { !$0.isCorrect }.map(\.questionID))
        return quiz.questions.filter { wrong.contains($0.id) }
    }

    /// What goes back to the model as `start_quiz`'s result.
    public func response(for quiz: StudyQuiz) -> JSONValue {
        let byID = Dictionary(answers.map { ($0.questionID, $0) }, uniquingKeysWith: { _, last in last })
        let items: [JSONValue] = quiz.questions.compactMap { question in
            guard let answer = byID[question.id] else { return nil }
            var item: [String: JSONValue] = [
                "n": .number(Double(question.id)),
                "type": .string(question.kind.rawValue),
                "question": .string(question.prompt),
                "expected": .string(question.answer),
                "correct": .bool(answer.isCorrect),
            ]
            if !answer.given.isEmpty { item["given"] = .string(answer.given) }
            if !question.isChecked { item["self_graded"] = true }
            return .object(item)
        }
        var object: [String: JSONValue] = [
            "correct": .number(Double(correctCount)),
            "answered": .number(Double(answeredCount)),
            "total": .number(Double(total)),
            "questions": .array(items),
            "note": "The app already shows the score and the questions missed with their answers; don't repeat them. In one to three short sentences: what to review, and for short answers marked wrong, what was missing. Offer nothing else.",
        ]
        if let reply, !reply.isEmpty {
            object["reply"] = .string(reply)
            object["note"] = "The person stopped the quiz early and wrote the reply. Answer the reply; mention the score only if it helps."
        } else if !isComplete {
            object["note"] = "The person stopped the quiz early. In one or two short sentences, say how it went so far. Don't repeat what the app shows."
        }
        return .object(object)
    }
}
