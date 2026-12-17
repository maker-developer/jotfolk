import Foundation

/// Turns Markdown that an AI model writes into Jotfolk blocks: `## Title` becomes a heading,
/// `- item` a bulleted item, `1. step` a numbered one, `- [ ] task` a to-do, `> words` a quote,
/// and `**bold**`, `*italic*`, `~~struck~~` and `==highlighted==` become real formatting instead
/// of symbols left in the text.
///
/// Models often send a whole page as one block of Markdown, or a bulleted block whose text still
/// starts with "- ". Both come out as clean blocks.
public enum MarkdownBlocks {
    public struct Line: Equatable, Sendable {
        public var type: BlockType
        public var text: String
        public var rich: RichText
        public var indent: Int
        public var isChecked: Bool
        /// The language a code fence named ("```swift"), if any.
        public var language: CodeLanguage?
        /// Set for a fenced code block: the lines between the fences, as they were.
        public var isCode: Bool { type == .code }

        public init(type: BlockType, text: String, rich: RichText = .empty, indent: Int = 0, isChecked: Bool = false, language: CodeLanguage? = nil) {
            self.language = language
            self.type = type
            self.text = text
            self.rich = rich
            self.indent = indent
            self.isChecked = isChecked
        }
    }

    /// The blocks in `text`. Lines without Markdown of their own take `type` (a bulleted spec's
    /// plain lines stay bulleted); a heading spec gives its type to the first line only.
    /// Tables are left whole: lines starting with "|" come back as one paragraph line each run,
    /// joined, for the caller to read as a table.
    /// With `exactHeadings`, "#" is a large heading (a Markdown file's own title), as in
    /// `line(_:exactHeadings:)`.
    public static func lines(_ text: String, as type: BlockType = .paragraph, exactHeadings: Bool = false) -> [Line] {
        var result: [Line] = []
        var code: [String]?
        var codeLanguage: CodeLanguage?
        var table: [String] = []
        var isFirst = true

        func flushTable() {
            guard !table.isEmpty else { return }
            result.append(Line(type: .table, text: table.joined(separator: "\n")))
            table = []
        }

        for raw in text.components(separatedBy: .newlines) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            // Fenced code: kept verbatim in one code block.
            if trimmed.hasPrefix("```") {
                if let lines = code {
                    result.append(Line(type: .code, text: lines.joined(separator: "\n"), language: codeLanguage))
                    code = nil
                } else {
                    flushTable()
                    code = []
                    codeLanguage = CodeLanguage(fence: String(trimmed.dropFirst(3)))
                }
                continue
            }
            if code != nil {
                code?.append(raw)
                continue
            }
            if trimmed.hasPrefix("|") {
                table.append(trimmed)
                continue
            }
            flushTable()
            guard !trimmed.isEmpty else { continue }
            // A rule ("---", "***") has no block of its own here: the spacing already parts things.
            if trimmed.count >= 3, Set(trimmed).isSubset(of: ["-", "*", "_", " "]), Set(trimmed).count <= 2 { continue }

            let indent = min(leadingIndent(raw), BlockEditing.maxIndent)
            var line = parseLine(trimmed, exactHeadings: exactHeadings)
            if line.type == .paragraph, !line.hasMarker {
                if type.isHeading {
                    if isFirst { line.type = type }
                } else if [.bulleted, .numbered, .todo, .quote, .callout, .toggle].contains(type) {
                    line.type = type
                }
            }
            let (clean, rich) = inline(line.body)
            guard !clean.isEmpty || line.type == .todo else { continue }
            result.append(Line(
                type: line.type,
                text: clean,
                rich: rich,
                indent: line.type.isHeading ? 0 : indent,
                isChecked: line.isChecked
            ))
            isFirst = false
        }
        if let lines = code { result.append(Line(type: .code, text: lines.joined(separator: "\n"))) }
        flushTable()
        return result
    }

    /// True when `text` holds Markdown that `lines` would turn into blocks or formatting.
    public static func containsMarkdown(_ text: String) -> Bool {
        if text.contains("**") || text.contains("__") || text.contains("~~") || text.contains("==") { return true }
        return text.components(separatedBy: .newlines).contains { line in
            parseLine(line.trimmingCharacters(in: .whitespaces)).hasMarker
        }
    }

    // MARK: - Lines

    private struct ParsedLine {
        var type: BlockType
        var body: String
        var isChecked = false
        /// The line started with Markdown of its own ("## ", "- ", "1. "…).
        var hasMarker = true
    }

    /// One line of Markdown (already trimmed) as a block, with its formatting. With
    /// `exactHeadings`, "#" is a large heading, "##" a medium one and "###" a small one, as in
    /// documents written by people (Notion's export); otherwise "#" and "##" are both medium, as
    /// AI answers use "#" for their own title. `nil` for an empty line.
    public static func line(_ trimmed: String, exactHeadings: Bool) -> Line? {
        let parsed = parseLine(trimmed, exactHeadings: exactHeadings)
        let (clean, rich) = inline(parsed.body)
        guard !clean.isEmpty || parsed.type == .todo else { return nil }
        return Line(type: parsed.type, text: clean, rich: rich, isChecked: parsed.isChecked)
    }

    private static func parseLine(_ line: String, exactHeadings: Bool = false) -> ParsedLine {
        if exactHeadings {
            if let rest = strip(line, prefixes: ["# "]) { return ParsedLine(type: .heading1, body: rest) }
            if let rest = strip(line, prefixes: ["## "]) { return ParsedLine(type: .heading2, body: rest) }
        }
        if let rest = strip(line, prefixes: ["#### ", "### "]) { return ParsedLine(type: .heading3, body: rest) }
        if let rest = strip(line, prefixes: ["## ", "# "]) { return ParsedLine(type: .heading2, body: rest) }
        for bullet in ["- ", "* ", "+ ", "• "] {
            guard let rest = strip(line, prefixes: [bullet]) else { continue }
            if let task = strip(rest, prefixes: ["[ ] "]) { return ParsedLine(type: .todo, body: task) }
            if let task = strip(rest, prefixes: ["[x] ", "[X] "]) { return ParsedLine(type: .todo, body: task, isChecked: true) }
            return ParsedLine(type: .bulleted, body: rest)
        }
        if let rest = strip(line, prefixes: ["[ ] "]) { return ParsedLine(type: .todo, body: rest) }
        if let rest = strip(line, prefixes: ["[x] ", "[X] "]) { return ParsedLine(type: .todo, body: rest, isChecked: true) }
        if let rest = strip(line, prefixes: ["> "]) ?? (line == ">" ? "" : nil) { return ParsedLine(type: .quote, body: rest) }
        // "1. ", "2) ", up to three digits.
        let digits = line.prefix(while: \.isNumber)
        if (1...3).contains(digits.count) {
            let after = line.dropFirst(digits.count)
            if after.hasPrefix(". ") || after.hasPrefix(") ") {
                return ParsedLine(type: .numbered, body: String(after.dropFirst(2)))
            }
        }
        return ParsedLine(type: .paragraph, body: line, hasMarker: false)
    }

    private static func strip(_ line: String, prefixes: [String]) -> String? {
        for prefix in prefixes where line.hasPrefix(prefix) {
            return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// Two spaces or a tab per level, as list items are nested in Markdown.
    private static func leadingIndent(_ line: String) -> Int {
        var spaces = 0
        for character in line {
            if character == " " { spaces += 1 } else if character == "\t" { spaces += 2 } else { break }
        }
        return spaces / 2
    }

    // MARK: - Inline

    /// The text without its Markdown symbols, and the formatting they stood for.
    public static func inline(_ text: String) -> (String, RichText) {
        let characters = Array(text)
        var output = ""
        var marks: [TextMarks] = []
        render(characters[...], marks: [], into: &output, &marks)
        let rich = marks.contains { !$0.isEmpty } ? RichText(perUnit: marks) : .empty
        return (output, rich)
    }

    /// Pairs that wrap formatted text, longest first so "**" wins over "*".
    private static let pairs: [(token: String, mark: TextMarks?)] = [
        ("**", .bold), ("__", .bold), ("~~", .strikethrough), ("==", .highlight),
        ("*", .italic), ("_", .italic), ("`", nil),
    ]

    private static func render(_ characters: ArraySlice<Character>, marks current: TextMarks, into output: inout String, _ marks: inout [TextMarks]) {
        var index = characters.startIndex
        func emit(_ character: Character) {
            output.append(character)
            marks.append(contentsOf: Array(repeating: current, count: character.utf16.count))
        }
        while index < characters.endIndex {
            let character = characters[index]
            // A link: keep its words, drop the address.
            if character == "[", let close = characters[index...].firstIndex(of: "]"),
               close + 1 < characters.endIndex, characters[close + 1] == "(",
               let end = characters[(close + 1)...].firstIndex(of: ")") {
                render(characters[(index + 1)..<close], marks: current, into: &output, &marks)
                index = end + 1
                continue
            }
            if let (token, mark, close) = opening(at: index, in: characters) {
                let inner = characters[(index + token.count)..<close]
                render(inner, marks: mark.map { current.union($0) } ?? current, into: &output, &marks)
                index = close + token.count
                continue
            }
            emit(character)
            index += 1
        }
    }

    /// A formatting pair that opens at `index` and closes later on the line.
    private static func opening(at index: Int, in characters: ArraySlice<Character>) -> (String, TextMarks?, Int)? {
        for (token, mark) in pairs {
            let length = token.count
            guard index + length <= characters.endIndex,
                  String(characters[index..<(index + length)]) == token else { continue }
            let start = index + length
            // Something must be inside, and it can't start with a space ("2 * 3 * 4").
            guard start < characters.endIndex, !characters[start].isWhitespace else { continue }
            // "_" inside a word (snake_case) is not formatting.
            if token.hasPrefix("_"), index > characters.startIndex, characters[index - 1].isLetter || characters[index - 1].isNumber { continue }
            var search = start + 1
            while search + length <= characters.endIndex {
                if String(characters[search..<(search + length)]) == token, !characters[search - 1].isWhitespace {
                    // A single "*" or "_" next to another one is part of a longer token.
                    let after = search + length
                    if length == 1, after < characters.endIndex, characters[after] == characters[search] {
                        search += 2
                        continue
                    }
                    if token.hasPrefix("_"), after < characters.endIndex, characters[after].isLetter || characters[after].isNumber {
                        search += 1
                        continue
                    }
                    return (token, mark, search)
                }
                search += 1
            }
        }
        return nil
    }
}

extension BlockType {
    var isHeading: Bool { self == .heading1 || self == .heading2 || self == .heading3 }
}
