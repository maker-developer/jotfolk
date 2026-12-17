import Foundation

/// An objective check of code the assistant wrote, with no AI: how many lines, whether every
/// bracket it opens is closed (outside strings and comments), whether a string or comment is
/// left open, and whether it left a placeholder ("// ...", "rest of the code", "TODO") instead of
/// writing the code. The model gets this verdict instead of judging a file "by eye", which is
/// what kept it rewriting complete files.
public struct CodeCheck: Equatable, Sendable {
    public var lines: Int
    public var problems: [String]

    public var isComplete: Bool { problems.isEmpty }

    public init(lines: Int, problems: [String]) {
        self.lines = lines
        self.problems = problems
    }

    /// Checks one piece of code. `language` only decides the comment and string marks: the
    /// C family (Swift, JavaScript, Java, Kotlin, C, Go, Rust…) and Python/shell/Ruby.
    public static func check(_ code: String, language: CodeLanguage = .plain) -> CodeCheck {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let lineCount = trimmed.isEmpty ? 0 : trimmed.components(separatedBy: "\n").count
        guard !trimmed.isEmpty else { return CodeCheck(lines: 0, problems: ["The code block is empty."]) }
        var problems: [String] = []
        problems += brackets(in: code, hashComments: hashCommentLanguages.contains(language), backticks: backtickLanguages.contains(language))
        problems += placeholders(in: code)
        return CodeCheck(lines: lineCount, problems: problems)
    }

    /// Several code blocks of one page, as one verdict.
    public static func check(blocks: [(code: String, language: CodeLanguage)]) -> CodeCheck {
        guard !blocks.isEmpty else { return CodeCheck(lines: 0, problems: []) }
        var lines = 0
        var problems: [String] = []
        for (index, block) in blocks.enumerated() {
            let one = check(block.code, language: block.language)
            lines += one.lines
            let prefix = blocks.count > 1 ? "Code block \(index + 1): " : ""
            problems += one.problems.map { prefix + $0 }
        }
        return CodeCheck(lines: lines, problems: problems)
    }

    /// What goes back to the model with the result of a write.
    public var response: JSONValue {
        [
            "lines": .number(Double(lines)),
            "complete": .bool(isComplete),
            "problems": .array(problems.map(JSONValue.string)),
            "verdict": .string(isComplete
                ? "Complete: every bracket is closed and nothing is left as a placeholder. This piece is done; don't rewrite it. Mark it done and go to the next piece."
                : "Not complete: fix exactly these problems (edit_block on the code block, or write_page), nothing else."),
        ]
    }

    // MARK: - Brackets

    static let hashCommentLanguages: Set<CodeLanguage> = [.python, .ruby, .shell, .yaml]
    /// Where a backtick opens a string (template literals, Go raw strings).
    static let backtickLanguages: Set<CodeLanguage> = [.javascript, .typescript, .go]

    private static func brackets(in code: String, hashComments: Bool, backticks: Bool) -> [String] {
        let pairs: [Character: Character] = [")": "(", "]": "[", "}": "{"]
        var stack: [(Character, Int)] = []
        var problems: [String] = []
        let chars = Array(code)
        var index = 0
        var line = 1
        func peek(_ offset: Int) -> Character? { index + offset < chars.count ? chars[index + offset] : nil }
        while index < chars.count {
            let char = chars[index]
            if char == "\n" { line += 1; index += 1; continue }
            // Comments.
            if !hashComments, char == "/", peek(1) == "/" {
                while index < chars.count, chars[index] != "\n" { index += 1 }
                continue
            }
            if hashComments, char == "#" {
                while index < chars.count, chars[index] != "\n" { index += 1 }
                continue
            }
            if !hashComments, char == "/", peek(1) == "*" {
                let start = line
                index += 2
                var closed = false
                while index < chars.count {
                    if chars[index] == "\n" { line += 1 }
                    if chars[index] == "*", peek(1) == "/" { index += 2; closed = true; break }
                    index += 1
                }
                if !closed { problems.append("A /* comment opened on line \(start) is never closed.") }
                continue
            }
            // Strings: triple quotes, then single-line ones.
            if char == "\"" || char == "'" || (char == "`" && backticks) {
                let quote = char
                if peek(1) == quote, peek(2) == quote {
                    let start = line
                    index += 3
                    var closed = false
                    while index < chars.count {
                        if chars[index] == "\n" { line += 1 }
                        if chars[index] == "\\" { index += 2; continue }
                        if chars[index] == quote, peek(1) == quote, peek(2) == quote { index += 3; closed = true; break }
                        index += 1
                    }
                    if !closed { problems.append("A \(String(repeating: quote, count: 3)) string opened on line \(start) is never closed.") }
                    continue
                }
                // An apostrophe in Swift/C-family code that isn't a char literal is left alone.
                if quote == "'", !hashComments, !(peek(2) == "'" || (peek(1) == "\\" && peek(3) == "'")) { index += 1; continue }
                let start = line
                index += 1
                var closed = false
                while index < chars.count, chars[index] != "\n" || quote == "`" {
                    if chars[index] == "\n" { line += 1 }
                    if chars[index] == "\\" { index += 2; continue }
                    if chars[index] == quote { closed = true; index += 1; break }
                    index += 1
                }
                if !closed { problems.append("A string opened on line \(start) is never closed.") }
                continue
            }
            if "([{".contains(char) {
                stack.append((char, line))
            } else if let open = pairs[char] {
                if let last = stack.last, last.0 == open {
                    stack.removeLast()
                } else {
                    problems.append("Line \(line): “\(char)” closes nothing open" + (stack.last.map { " (the open one is “\($0.0)” from line \($0.1))" } ?? "") + ".")
                    if let last = stack.last, pairs.values.contains(last.0) {
                        // Resynchronise on a mismatch, so one slip doesn't flood the list.
                        if stack.contains(where: { $0.0 == open }) {
                            while let top = stack.last, top.0 != open { stack.removeLast() }
                            stack.removeLast()
                        }
                    }
                }
            }
            index += 1
        }
        for (open, at) in stack.suffix(5) {
            problems.append("“\(open)” opened on line \(at) is never closed: the code is cut off or a closing bracket is missing.")
        }
        if stack.count > 5 { problems.append("\(stack.count - 5) more brackets are never closed.") }
        return Array(problems.prefix(8))
    }

    // MARK: - Placeholders

    /// Words models write in place of code they didn't write.
    private static let placeholderPatterns: [String] = [
        #"^\s*(//|#|/\*)\s*(\.\.\.|…)"#,
        #"^\s*(\.\.\.|…)\s*$"#,
        #"(?i)\b(rest of (the )?(code|implementation|file)|resto del (código|codigo|archivo)|same as (before|above)|igual que (antes|arriba)|(code|código) (goes|va) (here|aquí|aqui)|implementation (goes )?here|implement(ar)? (this|esto) (later|después|despues))\b"#,
        #"(?i)(//|#)\s*(TODO|FIXME)\b"#,
    ]

    private static func placeholders(in code: String) -> [String] {
        var found: [String] = []
        for (number, line) in code.components(separatedBy: "\n").enumerated() {
            for pattern in placeholderPatterns where line.range(of: pattern, options: .regularExpression) != nil {
                found.append("Line \(number + 1) is a placeholder, not code: “\(line.trimmingCharacters(in: .whitespaces).prefix(80))”. Write the real code there.")
                break
            }
            if found.count == 4 { break }
        }
        return found
    }
}
