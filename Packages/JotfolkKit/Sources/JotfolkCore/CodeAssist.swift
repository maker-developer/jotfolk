import Foundation

// Code written or fixed by the assistant: what it's told, what it answers, and what must never
// leave the device. It gets the code, the names and kinds of the columns, and what went wrong;
// never the rows.

/// Some data as the assistant knows it: its name and its columns, without what's in them.
public struct CodeTableSketch: Sendable, Equatable {
    public struct Column: Sendable, Equatable {
        public var name: String
        public var kind: String
    }

    public var name: String
    public var columns: [Column]
    /// The one `data()` reads.
    public var isChosen: Bool

    public init(name: String, table: SheetTable, isChosen: Bool) {
        self.name = name
        self.isChosen = isChosen
        columns = CodeTables.distinct(table.columns).enumerated().map { index, column in
            Column(name: column, kind: Self.kind(table.rows.compactMap { $0.indices.contains(index) && $0[index] != .empty ? $0[index] : nil }))
        }
    }

    private static func kind(_ cells: [SheetValue]) -> String {
        guard !cells.isEmpty else { return "empty" }
        let most = Double(cells.count) * 0.6
        func many(_ test: (SheetValue) -> Bool) -> Bool { Double(cells.count(where: test)) > most }
        if many({ if case .number = $0 { true } else { false } }) { return "number" }
        if many({ if case .bool = $0 { true } else { false } }) { return "true/false" }
        if many({ $0.text.wholeMatch(of: /\d{4}-\d{2}-\d{2}.*/) != nil }) { return "date" }
        return "text"
    }

    var line: String {
        let columns = columns.prefix(40).map { "\"\($0.name)\" (\($0.kind))" }.joined(separator: ", ")
        return "- \"\(name)\"\(isChosen ? " [what data() reads]" : ""): \(columns)"
    }
}

public enum CodeAssist {
    public static func system(language: CodeLanguage, isOpen: Bool, spanish: Bool) -> String {
        let language = language.runs ? language : .javascript
        let words = spanish ? "Spanish" : "English"
        var text = """
        You write code that runs inside a note of the Jotfolk app, for a person who may not know how to program. You are given what they ask for, the code there is, and the names of their data.

        Answer with one or two short sentences in \(words), in plain words with no jargon, saying what the code does or what was wrong, and then the WHOLE code in a single fenced block marked with its language. No other code, no lists, no headings. If what they ask can't be done here, say why in one sentence and give no code. If they only ask something about the code, answer in a few plain sentences and give no code.

        Keep what they have that still works, including its names and comments: change only what's needed. Write comments and texts people see in \(words). Write short, clear code. Never make up columns: use the ones given, spelled exactly. The data may have blanks. You don't see the rows, so don't guess what they hold: when a value of theirs is needed, let them choose it with a control.
        """
        text += isOpen
            ? "\n\nThere is no code yet. Use \(language == .python ? "Python" : "JavaScript") unless they ask for Python, JavaScript or SQL."
            : "\n\nWrite it in \(language.title), whatever the code there is."
        text += "\n\nThere is no internet, no files and no page (no DOM). It runs from top to bottom and has 8 seconds."
        if isOpen || language != .sql { text += "\n\n" + functions(language, spanish: spanish) }
        if isOpen || language == .sql {
            text += "\n\nSQL is SQLite, only to read: each table is one of their data by its name in double quotes, and \(spanish ? "datos" : "data") is the chosen one. Dates are texts like 2026-12-21. Each SELECT shows a table."
        }
        return text
    }

    private static func functions(_ language: CodeLanguage, spanish: Bool) -> String {
        let python = language == .python
        func n(_ name: String) -> String { CodeFunction.all(for: language).first { $0.name == name }?.title(spanish: spanish) ?? name }
        let kinds = spanish ? "\"barras\", \"linea\", \"area\", \"rosquilla\"" : "\"bars\", \"line\", \"area\", \"donut\""
        let limits = python ? "min=0, max=100, step=1" : "{ min: 0, max: 100, step: 1 }"
        return """
        Always there, without importing them:
        - \(n("data"))() gives the rows of the chosen data and \(n("data"))("Name") those of another, each row \(python ? "a dict" : "an object") by column. Numbers are numbers, dates are texts like "2026-12-21", blanks are \(python ? "None" : "null").
        \(python ? "- df() and df(\"Name\") give the same as a pandas DataFrame, with dates as datetimes.\n" : "")- \(n("input"))("Label", 100, \(limits)) draws a control and gives its value: number, text or true/false by its starting value, which is always needed.
        - \(n("choice"))("Label", [options]) lets them choose one. \(n("column"))("Label", "\(spanish ? "numero" : "number")") lets them choose a column ("\(spanish ? "numero" : "number")", "\(spanish ? "fecha" : "date")" or "\(spanish ? "texto" : "text")").
        - \(n("metric"))("Label", value) shows a big figure, \(n("table"))(rows, "Title") a table, \(n("chart"))(kind, values, "Title") a chart (\(kinds)) of a \(python ? "dict, a Series or a DataFrame" : "{ label: number } object or rows"), \(n("show"))(text) a text.
        - \(n("sum")), \(n("average")), \(n("median")) take a list of numbers, or rows and a column. \(n("group"))(rows, "Column") gives \(python ? "a dict" : "a Map") of value to rows. \(n("month"))(date) gives "2026-12".\(python ? "" : " \(n("round"))(number, places).") \(spanish ? "hoy" : "today") is \(python ? "a date" : "today's date as a text").
        \(python ? "Only NumPy, pandas and Python's own library can be imported; never matplotlib." : "Nothing can be imported or required.") End by showing something.
        """
    }

    /// What it's asked: the request, the code, what went wrong and the data's names.
    public static func ask(_ request: String, code: String, language: CodeLanguage, error: String? = nil, line: Int? = nil, part: ClosedRange<Int>? = nil, tables: [CodeTableSketch]) -> String {
        var parts = [request]
        if !code.isEmpty { parts.append("The code there is:\n" + fenced(code, language)) }
        if let part, let text = lines(part, of: code) {
            parts.append("They picked lines \(part.lowerBound) to \(part.upperBound), and mean only those:\n" + fenced(text, language) + "\nLeave every other line exactly as it is, unless the change can't work without it. Still give the whole code.")
        }
        if let error { parts.append("Running it gives this error" + (line.map { " on line \($0)" } ?? "") + ":\n" + error) }
        parts.append(tables.isEmpty ? "There is no data to read." : "Their data (names and columns only):\n" + tables.map(\.line).joined(separator: "\n"))
        return parts.joined(separator: "\n\n")
    }

    private static func fenced(_ code: String, _ language: CodeLanguage) -> String {
        "````\(language.rawValue)\n\(code)\n````"
    }

    /// Some lines of a code, from 1.
    public static func lines(_ range: ClosedRange<Int>, of code: String) -> String? {
        let all = code.components(separatedBy: "\n")
        guard range.lowerBound >= 1, range.lowerBound <= all.count else { return nil }
        return all[(range.lowerBound - 1)...(min(range.upperBound, all.count) - 1)].joined(separator: "\n")
    }

    // MARK: - Explaining

    /// What a few lines of the code do.
    public struct Note: Equatable, Sendable, Identifiable {
        public var lines: ClosedRange<Int>
        public var text: String
        public var id: Int { lines.lowerBound }
    }

    public static func explainer(spanish: Bool) -> String {
        """
        You explain code from a note of the Jotfolk app to someone who has never programmed. Write in \(spanish ? "Spanish" : "English"), warmly and plainly, with no jargon; when a programming word is unavoidable, say what it means.

        Answer with one sentence that says what it all does. Then go through it in order, a line of text for each part, written exactly like this:
        3-5 | What those lines do and why.
        The numbers are the first and last line of the part, or one number for one line. Group lines that work together, skip blank ones, and use at most 12 parts of one or two short sentences. No code blocks, no lists, no headings, nothing else.
        """
    }

    /// The code with its lines numbered, to be explained whole or in part.
    public static func explain(_ code: String, language: CodeLanguage, part: ClosedRange<Int>?) -> String {
        let numbered = code.components(separatedBy: "\n").enumerated().map { "\($0.offset + 1)\t\($0.element)" }.joined(separator: "\n")
        return (part.map { "Explain only lines \($0.lowerBound) to \($0.upperBound) of this code:" } ?? "Explain this code:") + "\n" + fenced(numbered, language)
    }

    /// The sentence about it all, and its parts in order. Lines that aren't there are left out.
    public static func notes(_ text: String, lineCount: Int) -> (summary: String, notes: [Note]) {
        var summary: [String] = [], notes: [Note] = []
        for line in text.components(separatedBy: .newlines) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("```") else { continue }
            if let match = line.wholeMatch(of: /[^\d|]{0,10}(\d+)(?:\s*[-–]\s*(\d+))?\s*\|\s*(.+)/), let first = Int(match.1) {
                let last = min(match.2.flatMap { Int($0) } ?? first, lineCount)
                if first >= 1, first <= last, !notes.contains(where: { $0.id == first }) { notes.append(Note(lines: first...last, text: String(match.3))) }
            } else if notes.isEmpty {
                summary.append(line)
            } else {
                notes[notes.count - 1].text += " " + line
            }
        }
        return (summary.joined(separator: "\n"), notes.sorted { $0.id < $1.id })
    }

    // MARK: - Its answer

    public struct Answer: Equatable, Sendable {
        public var words: String
        public var code: String?
        public var language: CodeLanguage?
    }

    /// Takes the words and the code apart. An answer cut off before its block closed has no code.
    public static func read(_ text: String) -> Answer {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var words: [String] = [], best: (code: [String], name: String)?
        var open: (fence: String, name: String, code: [String])?
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if var block = open {
                if trimmed.count >= block.fence.count, trimmed.allSatisfy({ $0 == "`" }) {
                    if best == nil || block.code.count > best!.code.count { best = (block.code, block.name) }
                    open = nil
                } else {
                    block.code.append(line)
                    open = block
                }
            } else if trimmed.hasPrefix("```") {
                let fence = String(trimmed.prefix { $0 == "`" })
                open = (fence, trimmed.dropFirst(fence.count).trimmingCharacters(in: .whitespaces), [])
            } else {
                words.append(line)
            }
        }
        let code = best.map { $0.code.joined(separator: "\n").trimmingCharacters(in: .newlines) }
        return Answer(
            words: words.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
            code: code?.isEmpty == false ? code : nil,
            language: best.flatMap { CodeLanguage(fence: $0.name) }
        )
    }

    // MARK: - What stays on the device

    /// An error's words without what the cells hold: a language often quotes the value it
    /// tripped on. What the code or the columns already say stays.
    public static func clean(_ error: String, code: String, tables: [SheetTable]) -> String {
        var values: Set<String> = []
        let known = code + "\n" + tables.flatMap(\.columns).joined(separator: "\n")
        for cell in tables.lazy.flatMap(\.rows).joined() {
            let text: String
            switch cell {
            case .empty, .error, .bool: continue
            case .number(let number): text = SheetNumber.plain(number)
            case .text(let words): text = words.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if text.count > 1, error.contains(text), !known.contains(text) { values.insert(text) }
        }
        var clean = error
        for value in values.sorted(by: { $0.count > $1.count }) { clean = clean.replacingOccurrences(of: value, with: "…") }
        return String(clean.prefix(600))
    }
}
