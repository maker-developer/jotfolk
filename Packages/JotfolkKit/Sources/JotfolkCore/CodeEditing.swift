import Foundation

/// A change to a text of code: what it replaces, with what, and where the selection ends up.
/// Offsets are UTF-16, like the text views'.
public struct CodeEdit: Equatable, Sendable {
    public var range: Range<Int>
    public var text: String
    public var selection: Range<Int>

    public init(range: Range<Int>, text: String, selection: Range<Int>) {
        self.range = range
        self.text = text
        self.selection = selection
    }

    public func applied(to code: String) -> String {
        (code as NSString).replacingCharacters(in: NSRange(location: range.lowerBound, length: range.count), with: text)
    }
}

/// How code is written: what closes by itself, how lines are indented, and what the keys over
/// the keyboard do. `nil` means the key does what it always does.
public enum CodeTyping {
    static let pairs: [String: String] = ["(": ")", "[": "]", "{": "}"]
    static let closers: Set<String> = [")", "]", "}"]

    static func quotes(_ language: CodeLanguage) -> Set<String> {
        switch language {
        case .plain, .yaml: ["\""]
        case .json, .swift, .rust, .c, .cpp, .csharp, .java: ["\""]
        case .javascript, .typescript, .go, .shell: ["\"", "'", "`"]
        default: ["\"", "'"]
        }
    }

    /// One step of indentation: what the text already uses, else the language's custom.
    public static func unit(in code: String, language: CodeLanguage) -> String {
        for line in code.split(separator: "\n").prefix(400) {
            if line.first == "\t" { return "\t" }
            let spaces = line.prefix { $0 == " " }.count
            if spaces == 2 || spaces == 4, spaces < line.count { return String(repeating: " ", count: spaces) }
        }
        return switch language {
        case .javascript, .typescript, .html, .css, .json, .yaml, .sql, .ruby, .shell: "  "
        default: "    "
        }
    }

    // MARK: - Typing

    /// What typing `typed` over `selection` does, when it's more than writing it.
    public static func typed(_ typed: String, in code: String, selection: Range<Int>, language: CodeLanguage) -> CodeEdit? {
        let text = code as NSString
        guard selection.upperBound <= text.length else { return nil }
        if typed == "\n" { return newLine(in: text, code: code, selection: selection, language: language) }
        guard typed.utf16.count == 1 else { return nil }
        let before = character(text, selection.lowerBound - 1), after = character(text, selection.upperBound)
        let isQuote = quotes(language).contains(typed)

        if !selection.isEmpty {
            // Around what's selected, which stays selected.
            guard let close = pairs[typed] ?? (isQuote ? typed : nil) else { return nil }
            let inside = text.substring(with: NSRange(selection))
            return CodeEdit(range: selection, text: typed + inside + close, selection: selection.lowerBound + 1..<selection.upperBound + 1)
        }
        let caret = selection.lowerBound
        let context = place(at: caret, in: code, language: language)
        // Typed over the one already there.
        if after == typed, closers.contains(typed) || (isQuote && context == .string && before != "\\"), context != .comment {
            return CodeEdit(range: caret..<caret, text: "", selection: caret + 1..<caret + 1)
        }
        if typed == "}" || typed == "]" || typed == ")" {
            // A closing sign alone on its line goes back a step.
            let start = text.lineRange(for: NSRange(location: caret, length: 0)).location
            let lead = text.substring(with: NSRange(location: start, length: caret - start))
            guard !lead.isEmpty, lead.allSatisfy({ $0 == " " || $0 == "\t" }) else { return nil }
            let less = dropping(unit(in: code, language: language), from: lead)
            return CodeEdit(range: start..<caret, text: less + typed, selection: start + less.utf16.count + 1..<start + less.utf16.count + 1)
        }
        guard context == .code else { return nil }
        let isFree = after == nil || after.map { " \t\n)]},;:".contains($0) } == true
        if let close = pairs[typed], isFree { return CodeEdit(range: caret..<caret, text: typed + close, selection: caret + 1..<caret + 1) }
        if isQuote, isFree, !isWord(before), before != typed {
            return CodeEdit(range: caret..<caret, text: typed + typed, selection: caret + 1..<caret + 1)
        }
        return nil
    }

    /// Return keeps the indentation, goes a step in after an opening sign, and puts the closing
    /// one on a line of its own.
    private static func newLine(in text: NSString, code: String, selection: Range<Int>, language: CodeLanguage) -> CodeEdit {
        let start = text.lineRange(for: NSRange(location: selection.lowerBound, length: 0)).location
        let line = text.substring(with: NSRange(location: start, length: selection.lowerBound - start))
        let lead = String(line.prefix { $0 == " " || $0 == "\t" })
        let last = line.last { $0 != " " && $0 != "\t" }.map(String.init) ?? ""
        let opens = place(at: selection.lowerBound, in: code, language: language) == .code && (pairs[last] != nil || (last == ":" && [.python, .yaml].contains(language)))
        guard opens else {
            let caret = selection.lowerBound + 1 + lead.utf16.count
            return CodeEdit(range: selection, text: "\n" + lead, selection: caret..<caret)
        }
        let step = unit(in: code, language: language)
        let inner = "\n" + lead + step
        let caret = selection.lowerBound + inner.utf16.count
        let closes = pairs[last] != nil && character(text, selection.upperBound) == pairs[last]
        return CodeEdit(range: selection, text: inner + (closes ? "\n" + lead : ""), selection: caret..<caret)
    }

    /// Backspace takes an empty pair whole, and a step of indentation at a time.
    public static func backspace(in code: String, selection: Range<Int>, language: CodeLanguage) -> CodeEdit? {
        let text = code as NSString
        guard selection.isEmpty, selection.lowerBound > 0, selection.upperBound <= text.length else { return nil }
        let caret = selection.lowerBound
        guard let before = character(text, caret - 1) else { return nil }
        if let after = character(text, caret), pairs[before] == after || (before == after && quotes(language).contains(before) && character(text, caret - 2) != "\\") {
            return CodeEdit(range: caret - 1..<caret + 1, text: "", selection: caret - 1..<caret - 1)
        }
        let start = text.lineRange(for: NSRange(location: caret, length: 0)).location
        let lead = text.substring(with: NSRange(location: start, length: caret - start))
        guard lead.count > 1, lead.allSatisfy({ $0 == " " }) else { return nil }
        let step = max(unit(in: code, language: language).count, 1)
        let keep = (lead.count - 1) / step * step
        return CodeEdit(range: start + keep..<caret, text: "", selection: start + keep..<start + keep)
    }

    // MARK: - Lines

    /// Tab: a step in, for every line when several are selected.
    public static func indent(in code: String, selection: Range<Int>, language: CodeLanguage) -> CodeEdit {
        let text = code as NSString
        let step = unit(in: code, language: language)
        if text.substring(with: NSRange(selection)).contains("\n") {
            return lines(in: text, selection) { $0.isEmpty ? $0 : step + $0 }
        }
        let start = text.lineRange(for: NSRange(location: selection.lowerBound, length: 0)).location
        // Up to the next mark.
        let written = step == "\t" ? step : String(repeating: " ", count: step.count - (selection.lowerBound - start) % step.count)
        let caret = selection.lowerBound + written.utf16.count
        return CodeEdit(range: selection, text: written, selection: caret..<caret)
    }

    public static func outdent(in code: String, selection: Range<Int>, language: CodeLanguage) -> CodeEdit {
        let step = unit(in: code, language: language)
        return lines(in: code as NSString, selection) { dropping(step, from: $0) }
    }

    /// Makes the selected lines a comment, or code again.
    public static func toggleComment(in code: String, selection: Range<Int>, language: CodeLanguage) -> CodeEdit? {
        guard let mark = commentMark(language) else { return nil }
        let text = code as NSString
        let whole = text.substring(with: NSRange(span(of: selection, in: text)))
        let written = whole.components(separatedBy: "\n").filter { !$0.allSatisfy(\.isWhitespace) }
        guard !written.isEmpty else { return nil }
        let isOff = written.allSatisfy { $0.drop { $0 == " " || $0 == "\t" }.hasPrefix(mark.0) }
        let column = written.map { $0.prefix { $0 == " " || $0 == "\t" }.count }.min() ?? 0
        return lines(in: text, selection) { line in
            if line.allSatisfy(\.isWhitespace) { return line }
            if isOff {
                let lead = line.prefix { $0 == " " || $0 == "\t" }
                var rest = String(line.dropFirst(lead.count + mark.0.count))
                if rest.first == " " { rest.removeFirst() }
                if !mark.1.isEmpty, rest.hasSuffix(mark.1) {
                    rest.removeLast(mark.1.count)
                    if rest.last == " " { rest.removeLast() }
                }
                return lead + rest
            }
            return line.prefix(column) + mark.0 + " " + line.dropFirst(column) + (mark.1.isEmpty ? "" : " " + mark.1)
        }
    }

    static func commentMark(_ language: CodeLanguage) -> (String, String)? {
        switch language {
        case .plain, .json: nil
        case .python, .ruby, .yaml, .shell: ("#", "")
        case .sql: ("--", "")
        case .html: ("<!--", "-->")
        case .css: ("/*", "*/")
        default: ("//", "")
        }
    }

    /// Swaps the selected lines with the one above or below.
    public static func move(in code: String, selection: Range<Int>, down: Bool) -> CodeEdit? {
        let text = code as NSString
        let own = span(of: selection, in: text)
        let block = text.substring(with: NSRange(own))
        if down {
            guard own.upperBound < text.length else { return nil }
            let next = span(of: own.upperBound + 1..<own.upperBound + 1, in: text)
            let line = text.substring(with: NSRange(next))
            let by = next.count + 1
            return CodeEdit(range: own.lowerBound..<next.upperBound, text: line + "\n" + block, selection: selection.lowerBound + by..<selection.upperBound + by)
        }
        guard own.lowerBound > 0 else { return nil }
        let last = span(of: own.lowerBound - 1..<own.lowerBound - 1, in: text)
        let line = text.substring(with: NSRange(last))
        let by = last.count + 1
        return CodeEdit(range: last.lowerBound..<own.upperBound, text: block + "\n" + line, selection: selection.lowerBound - by..<selection.upperBound - by)
    }

    public static func duplicate(in code: String, selection: Range<Int>) -> CodeEdit {
        let text = code as NSString
        let own = span(of: selection, in: text)
        let by = own.count + 1
        return CodeEdit(range: own.upperBound..<own.upperBound, text: "\n" + text.substring(with: NSRange(own)), selection: selection.lowerBound + by..<selection.upperBound + by)
    }

    public static func deleteLines(in code: String, selection: Range<Int>) -> CodeEdit {
        let text = code as NSString
        let own = span(of: selection, in: text)
        if own.upperBound < text.length { return CodeEdit(range: own.lowerBound..<own.upperBound + 1, text: "", selection: own.lowerBound..<own.lowerBound) }
        let start = max(own.lowerBound - 1, 0)
        return CodeEdit(range: start..<own.upperBound, text: "", selection: start..<start)
    }

    /// The whole lines a selection touches, without the last one's return.
    static func span(of selection: Range<Int>, in text: NSString) -> Range<Int> {
        var selection = selection
        // One that ends at the start of a line doesn't take that line.
        if !selection.isEmpty, character(text, selection.upperBound - 1) == "\n" { selection = selection.lowerBound..<selection.upperBound - 1 }
        let range = text.lineRange(for: NSRange(selection))
        var end = NSMaxRange(range)
        if end > range.location, end > selection.lowerBound, character(text, end - 1) == "\n" { end -= 1 }
        return range.location..<max(end, range.location)
    }

    private static func lines(in text: NSString, _ selection: Range<Int>, _ change: (String) -> String) -> CodeEdit {
        let own = span(of: selection, in: text)
        let old = text.substring(with: NSRange(own)).components(separatedBy: "\n")
        let new = old.map(change)
        let written = new.joined(separator: "\n")
        if selection.isEmpty || old.count == 1 {
            let by = written.utf16.count - own.count
            let start = max(selection.lowerBound + by, own.lowerBound)
            return CodeEdit(range: own, text: written, selection: start..<max(selection.upperBound + by, start))
        }
        return CodeEdit(range: own, text: written, selection: own.lowerBound..<own.lowerBound + written.utf16.count)
    }

    private static func dropping(_ step: String, from line: String) -> String {
        if line.first == "\t" { return String(line.dropFirst()) }
        let spaces = line.prefix { $0 == " " }.count
        return String(line.dropFirst(min(spaces, step == "\t" ? 4 : step.count)))
    }

    // MARK: - Where the caret is

    public enum Place: Sendable { case code, string, comment }

    /// Whether an offset is in code, inside quotes or in a comment.
    public static func place(at offset: Int, in code: String, language: CodeLanguage) -> Place {
        let units = Array(code.utf16)
        for token in CodeHighlighter.tokens(in: code, language: language, limit: .max) {
            if token.range.lowerBound >= offset { break }
            guard token.kind == .string || token.kind == .comment || (token.kind == .attribute && [34, 39].contains(units[token.range.lowerBound])) else { continue }
            if token.range.upperBound > offset { return token.kind == .comment ? .comment : .string }
            guard token.range.upperBound == offset else { continue }
            // At its very end: still inside if it was never closed.
            if token.kind == .comment { return units[token.range.lowerBound..<offset].suffix(2).elementsEqual([42, 47]) ? .code : .comment }
            if token.range.count == 1 || units[offset - 1] != units[token.range.lowerBound] || (token.range.count > 2 && units[offset - 2] == 92) { return .string }
        }
        return .code
    }

    /// The bracket beside the caret and its pair, to light both up.
    public static func bracketPair(at caret: Int, in code: String, language: CodeLanguage) -> (Int, Int)? {
        CodeReading(code, language: language).pair(at: caret)
    }

    struct Bracket { var at: Int; var opens: Bool; var pair: Int? }

    /// Every bracket out of strings and comments, with where its pair is.
    static func brackets(in code: String, tokens: [CodeHighlighter.Token]) -> [Bracket] {
        let units = Array(code.utf16)
        var skip = tokens.filter { $0.kind == .string || $0.kind == .comment }.map(\.range)[...]
        var found: [Bracket] = [], open: [(index: Int, unit: UInt16)] = []
        var i = 0
        while i < units.count {
            if let next = skip.first, i >= next.lowerBound { i = max(next.upperBound, i); skip.removeFirst(); continue }
            switch units[i] {
            case 40, 91, 123:
                open.append((found.count, units[i]))
                found.append(Bracket(at: i, opens: true))
            case 41, 93, 125:
                let wanted: UInt16 = units[i] == 41 ? 40 : units[i] - 2
                var bracket = Bracket(at: i, opens: false)
                if let last = open.last, last.unit == wanted {
                    open.removeLast()
                    bracket.pair = found[last.index].at
                    found[last.index].pair = i
                }
                found.append(bracket)
            default: break
            }
            i += 1
        }
        return found
    }

    static func character(_ text: NSString, _ at: Int) -> String? {
        at >= 0 && at < text.length ? text.substring(with: NSRange(location: at, length: 1)) : nil
    }

    static func isWord(_ character: String?) -> Bool {
        character?.unicodeScalars.first.map { CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "$" } ?? false
    }
}

/// A text of code read once: its colors, what folds and which brackets go together.
public struct CodeReading: Sendable {
    public let tokens: [CodeHighlighter.Token]
    public let folds: [CodeFold]
    private let pairs: [Int: Int]

    public init(_ code: String, language: CodeLanguage) {
        tokens = CodeHighlighter.tokens(in: code, language: language, limit: .max)
        let brackets = CodeTyping.brackets(in: code, tokens: tokens)
        folds = CodeFold.all(in: code, language: language, brackets: brackets)
        pairs = Dictionary(uniqueKeysWithValues: brackets.compactMap { bracket in bracket.pair.map { (bracket.at, $0) } })
    }

    /// The bracket beside the caret and its pair, in order.
    public func pair(at caret: Int) -> (Int, Int)? {
        for at in [caret - 1, caret] { if let other = pairs[at] { return (min(at, other), max(at, other)) } }
        return nil
    }
}

/// A piece of code that can be put away: its first line stays, and its closing one.
public struct CodeFold: Equatable, Sendable {
    /// The line it starts in, from 0.
    public var line: Int
    /// The last line that hides; the first is the one after `line`.
    public var last: Int

    public init(line: Int, last: Int) {
        self.line = line
        self.last = last
    }

    /// What can be folded: between brackets that open and close on different lines, or, where
    /// indentation is what counts, the lines further in than the one before.
    public static func all(in code: String, language: CodeLanguage) -> [CodeFold] {
        CodeReading(code, language: language).folds
    }

    static func all(in code: String, language: CodeLanguage, brackets: [CodeTyping.Bracket]) -> [CodeFold] {
        guard language != .plain else { return [] }
        let starts = lineStarts(code)
        var folds: [Int: CodeFold] = [:]
        if [.python, .yaml, .html, .ruby, .shell].contains(language) {
            let leads = code.components(separatedBy: "\n").map { line in line.allSatisfy(\.isWhitespace) ? nil : line.prefix { $0 == " " || $0 == "\t" }.count }
            // Lines still open, by how far in they are.
            var open: [(line: Int, lead: Int)] = []
            var end = 0
            func close(_ entry: (line: Int, lead: Int)) { if end > entry.line { folds[entry.line] = CodeFold(line: entry.line, last: end) } }
            for (index, lead) in leads.enumerated() {
                guard let lead else { continue }
                while let last = open.last, last.lead >= lead { close(last); open.removeLast() }
                open.append((index, lead))
                end = index
            }
            while let last = open.popLast() { close(last) }
        }
        for bracket in brackets where bracket.opens {
            guard let close = bracket.pair else { continue }
            let first = line(of: bracket.at, in: starts), last = line(of: close, in: starts) - 1
            // The widest one of each line.
            if last > first, folds[first].map({ last > $0.last }) ?? true { folds[first] = CodeFold(line: first, last: last) }
        }
        return folds.values.sorted { $0.line < $1.line }
    }

    /// Where each line starts, in UTF-16 offsets.
    public static func lineStarts(_ code: String) -> [Int] {
        var starts = [0], index = 0
        for unit in code.utf16 { index += 1; if unit == 10 { starts.append(index) } }
        return starts
    }

    /// The line an offset is in, from 0.
    public static func line(of offset: Int, in starts: [Int]) -> Int {
        var low = 0, high = starts.count - 1
        while low < high { let middle = (low + high + 1) / 2; if starts[middle] <= offset { low = middle } else { high = middle - 1 } }
        return low
    }
}
