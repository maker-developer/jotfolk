import Foundation

/// The language of a code block, which picks how its text is colored.
public enum CodeLanguage: String, CaseIterable, Sendable, Codable {
    case plain
    case swift, python, javascript, typescript, java, kotlin, c, cpp, csharp, go, rust, ruby, php
    case sql, html, css, json, yaml, shell

    /// The name shown in the code block's menu.
    public var title: String {
        switch self {
        case .plain: "Plain Text"
        case .swift: "Swift"
        case .python: "Python"
        case .javascript: "JavaScript"
        case .typescript: "TypeScript"
        case .java: "Java"
        case .kotlin: "Kotlin"
        case .c: "C"
        case .cpp: "C++"
        case .csharp: "C#"
        case .go: "Go"
        case .rust: "Rust"
        case .ruby: "Ruby"
        case .php: "PHP"
        case .sql: "SQL"
        case .html: "HTML"
        case .css: "CSS"
        case .json: "JSON"
        case .yaml: "YAML"
        case .shell: "Shell"
        }
    }

    /// The name written after a Markdown fence ("```swift"); empty for plain text.
    public var fenceName: String {
        self == .plain ? "" : rawValue
    }

    /// Reads a fence's language ("```py", "```TypeScript", "```c++"); `nil` for an unknown one.
    public init?(fence: String) {
        let name = fence.trimmingCharacters(in: .whitespaces).lowercased()
        let aliases: [String: CodeLanguage] = [
            "swift": .swift, "py": .python, "python": .python, "python3": .python,
            "js": .javascript, "javascript": .javascript, "jsx": .javascript, "node": .javascript,
            "ts": .typescript, "typescript": .typescript, "tsx": .typescript,
            "java": .java, "kt": .kotlin, "kotlin": .kotlin, "c": .c, "h": .c,
            "cpp": .cpp, "c++": .cpp, "cc": .cpp, "hpp": .cpp, "cs": .csharp, "csharp": .csharp, "c#": .csharp,
            "go": .go, "golang": .go, "rs": .rust, "rust": .rust, "rb": .ruby, "ruby": .ruby, "php": .php,
            "sql": .sql, "postgres": .sql, "postgresql": .sql, "mysql": .sql, "sqlite": .sql,
            "html": .html, "xml": .html, "svg": .html, "css": .css, "scss": .css,
            "json": .json, "yaml": .yaml, "yml": .yaml,
            "sh": .shell, "bash": .shell, "zsh": .shell, "shell": .shell, "console": .shell,
            "text": .plain, "txt": .plain, "plain": .plain, "plaintext": .plain,
        ]
        guard let language = aliases[name] else { return nil }
        self = language
    }

    /// A best guess from the code itself, for blocks nobody set a language on. Plain text when
    /// nothing stands out.
    public static func detect(_ code: String) -> CodeLanguage {
        let text = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .plain }
        func has(_ needle: String) -> Bool { text.contains(needle) }
        let whole = NSRange(location: 0, length: (text as NSString).length)
        func matches(_ pattern: String, options: NSRegularExpression.Options = [.anchorsMatchLines]) -> Bool {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return false }
            return regex.firstMatch(in: text, range: whole) != nil
        }
        if (text.hasPrefix("{") || text.hasPrefix("[")) && matches("^\\s*\"[^\"]+\"\\s*:") { return .json }
        if text.hasPrefix("<") && matches("</?[a-zA-Z][^>]*>") { return .html }
        if text.hasPrefix("#!") || matches("^\\s*\\$ ") || matches("^\\s*(sudo |brew |npm |git |cd |ls |echo |export )") { return .shell }
        if matches("^\\s*(select|insert into|update|delete from|create table|alter table|with)\\b", options: [.anchorsMatchLines, .caseInsensitive]) { return .sql }
        if has("<?php") { return .php }
        if matches("^\\s*(package main|func main\\(\\)|fmt\\.)") { return .go }
        if matches("^\\s*(import (SwiftUI|Foundation|UIKit)|func \\w+\\(|struct \\w+: |guard let |@(State|MainActor|Observable)\\b)") { return .swift }
        if matches("^\\s*(def \\w+\\(|from \\w+ import|import \\w+$|print\\(|if __name__|class \\w+(\\(.*\\))?:$|elif )") { return .python }
        if matches("^\\s*(fn \\w+|let mut |use std::|impl )") { return .rust }
        if matches("#include\\s*<") { return has("std::") || has("cout") ? .cpp : .c }
        if matches("^\\s*(public |private )?(static )?(class|void|int) \\w+.*\\{") && has("System.out") { return .java }
        if matches("^\\s*(fun \\w+\\(|val \\w+ = )") { return .kotlin }
        if matches("^\\s*using System") || has("Console.Write") { return .csharp }
        if matches("^\\s*(interface \\w+|type \\w+ = )") || matches(":\\s*(string|number|boolean)\\b") { return .typescript }
        if matches("^\\s*(const|let|var) \\w+ = |function \\w*\\(|=> |console\\.log|require\\(|export (default|const|function)") { return .javascript }
        if matches("^\\s*(def |end$|puts )") { return .ruby }
        if matches("^\\s*[.#]?[a-zA-Z][\\w-]*\\s*\\{") && matches("^\\s*[a-z-]+\\s*:\\s*[^;]+;") { return .css }
        // YAML: several "key: value" lines, so a note like "Nota: …" stays plain.
        if !has("{"), let keys = try? NSRegularExpression(pattern: "^[a-zA-Z_][\\w-]*:( |$)", options: [.anchorsMatchLines]),
           keys.numberOfMatches(in: text, range: whole) >= 2 { return .yaml }
        return .plain
    }
}

/// What a piece of code is, for coloring.
public enum CodeTokenKind: Sendable, Equatable {
    case keyword, string, number, comment, type, tag, attribute
}

/// Splits code into colored pieces. Ranges are in UTF-16 offsets, like the text views use.
/// A small hand-written scanner per family of languages: not a parser, but steady while
/// typing and quick enough to run on every keystroke.
public enum CodeHighlighter {
    public struct Token: Sendable, Equatable {
        public var range: Range<Int>
        public var kind: CodeTokenKind
    }

    /// The most text colored at once; longer blocks stay plain past it.
    public static let limit = 20_000

    public static func tokens(in code: String, language: CodeLanguage, limit: Int = limit) -> [Token] {
        guard language != .plain else { return [] }
        let units = Array(code.utf16.prefix(limit))
        switch language {
        case .html: return markup(units)
        case .json: return scan(units, rules: Rules(keywords: ["true", "false", "null"], lineComments: [], blockComment: nil, quotes: ["\""], keysAreAttributes: true))
        default: return scan(units, rules: Rules.for(language))
        }
    }

    // MARK: - Rules

    struct Rules {
        var keywords: Set<String>
        var lineComments: [String]
        var blockComment: (String, String)?
        var quotes: Set<Character>
        /// JSON and YAML keys read as attributes.
        var keysAreAttributes = false
        /// Words with a capital first letter read as types.
        var capitalizedTypes = true
        var caseInsensitive = false
        /// CSS: names before ":" read as attributes, "#fff" and ".class" as numbers and types.
        var isCSS = false
        /// Shell and YAML: "$name" and "key:".
        var isShell = false
        var isYAML = false

        static func `for`(_ language: CodeLanguage) -> Rules {
            let cStyle = ("/*", "*/")
            switch language {
            case .swift:
                return Rules(keywords: ["import", "func", "let", "var", "if", "else", "guard", "return", "struct", "class", "enum", "case", "switch", "default", "for", "in", "while", "repeat", "break", "continue", "protocol", "extension", "init", "self", "Self", "super", "nil", "true", "false", "try", "throw", "throws", "catch", "do", "async", "await", "private", "public", "internal", "fileprivate", "static", "final", "override", "mutating", "where", "some", "any", "as", "is", "defer", "typealias", "lazy", "weak", "inout", "@MainActor", "@State", "@Binding", "@Observable", "@Environment", "actor", "nonisolated", "get", "set"], lineComments: ["//"], blockComment: cStyle, quotes: ["\""])
            case .python:
                return Rules(keywords: ["def", "class", "return", "if", "elif", "else", "for", "while", "in", "not", "and", "or", "is", "None", "True", "False", "import", "from", "as", "with", "try", "except", "finally", "raise", "lambda", "yield", "pass", "break", "continue", "global", "nonlocal", "async", "await", "self", "print"], lineComments: ["#"], blockComment: nil, quotes: ["\"", "'"])
            case .javascript, .typescript:
                var words: Set<String> = ["function", "const", "let", "var", "return", "if", "else", "for", "while", "do", "switch", "case", "default", "break", "continue", "new", "this", "class", "extends", "super", "import", "export", "from", "as", "async", "await", "try", "catch", "finally", "throw", "typeof", "instanceof", "in", "of", "null", "undefined", "true", "false", "yield", "delete", "void", "static", "get", "set"]
                if language == .typescript { words.formUnion(["interface", "type", "enum", "implements", "public", "private", "protected", "readonly", "string", "number", "boolean", "any", "unknown", "never", "keyof", "namespace", "declare", "abstract"]) }
                return Rules(keywords: words, lineComments: ["//"], blockComment: cStyle, quotes: ["\"", "'", "`"])
            case .java, .kotlin, .csharp:
                return Rules(keywords: ["public", "private", "protected", "static", "final", "class", "interface", "enum", "extends", "implements", "new", "return", "if", "else", "for", "while", "do", "switch", "case", "default", "break", "continue", "try", "catch", "finally", "throw", "throws", "import", "package", "void", "int", "long", "double", "float", "boolean", "char", "byte", "short", "null", "true", "false", "this", "super", "var", "val", "fun", "when", "object", "data", "override", "open", "abstract", "using", "namespace", "string", "bool", "async", "await", "is", "as", "in", "out", "readonly", "const", "let"], lineComments: ["//"], blockComment: cStyle, quotes: ["\"", "'"])
            case .c, .cpp:
                return Rules(keywords: ["int", "char", "float", "double", "void", "long", "short", "unsigned", "signed", "const", "static", "struct", "union", "enum", "typedef", "return", "if", "else", "for", "while", "do", "switch", "case", "default", "break", "continue", "sizeof", "NULL", "nullptr", "true", "false", "class", "public", "private", "protected", "namespace", "using", "template", "typename", "new", "delete", "auto", "bool", "virtual", "override", "#include", "#define", "#ifdef", "#ifndef", "#endif", "#if", "#else", "std"], lineComments: ["//"], blockComment: cStyle, quotes: ["\"", "'"])
            case .go:
                return Rules(keywords: ["package", "import", "func", "return", "if", "else", "for", "range", "switch", "case", "default", "break", "continue", "go", "defer", "chan", "select", "struct", "interface", "type", "var", "const", "map", "nil", "true", "false", "make", "new", "string", "int", "bool", "error", "byte", "float64"], lineComments: ["//"], blockComment: cStyle, quotes: ["\"", "'", "`"])
            case .rust:
                return Rules(keywords: ["fn", "let", "mut", "const", "static", "struct", "enum", "impl", "trait", "pub", "use", "mod", "crate", "self", "Self", "super", "return", "if", "else", "match", "for", "while", "loop", "in", "break", "continue", "as", "ref", "move", "async", "await", "dyn", "where", "true", "false", "Some", "None", "Ok", "Err", "unsafe", "type"], lineComments: ["//"], blockComment: cStyle, quotes: ["\""])
            case .ruby:
                return Rules(keywords: ["def", "end", "class", "module", "if", "elsif", "else", "unless", "while", "until", "for", "in", "do", "return", "yield", "begin", "rescue", "ensure", "raise", "nil", "true", "false", "self", "require", "puts", "attr_accessor", "and", "or", "not", "then", "case", "when"], lineComments: ["#"], blockComment: nil, quotes: ["\"", "'"])
            case .php:
                return Rules(keywords: ["<?php", "?>", "function", "return", "if", "else", "elseif", "foreach", "for", "while", "as", "echo", "class", "public", "private", "protected", "static", "new", "null", "true", "false", "array", "use", "namespace", "try", "catch", "throw", "require", "include", "const"], lineComments: ["//", "#"], blockComment: cStyle, quotes: ["\"", "'"])
            case .sql:
                return Rules(keywords: ["select", "from", "where", "and", "or", "not", "insert", "into", "values", "update", "set", "delete", "create", "table", "alter", "drop", "index", "join", "left", "right", "inner", "outer", "on", "as", "group", "by", "order", "having", "limit", "offset", "distinct", "union", "all", "null", "is", "in", "like", "between", "exists", "case", "when", "then", "else", "end", "primary", "key", "foreign", "references", "default", "with", "returning", "count", "sum", "avg", "min", "max", "asc", "desc", "true", "false", "function", "returns", "begin", "language", "text", "integer", "uuid", "boolean", "timestamptz", "varchar"], lineComments: ["--"], blockComment: cStyle, quotes: ["'", "\""], capitalizedTypes: false, caseInsensitive: true)
            case .css:
                return Rules(keywords: ["!important", "@media", "@import", "@keyframes", "@font-face", "from", "to"], lineComments: [], blockComment: cStyle, quotes: ["\"", "'"], capitalizedTypes: false, isCSS: true)
            case .yaml:
                return Rules(keywords: ["true", "false", "null", "yes", "no"], lineComments: ["#"], blockComment: nil, quotes: ["\"", "'"], keysAreAttributes: true, capitalizedTypes: false, isYAML: true)
            case .shell:
                return Rules(keywords: ["if", "then", "else", "elif", "fi", "for", "in", "do", "done", "while", "case", "esac", "function", "return", "export", "local", "echo", "cd", "sudo", "exit", "source"], lineComments: ["#"], blockComment: nil, quotes: ["\"", "'"], capitalizedTypes: false, isShell: true)
            case .plain, .html, .json:
                return Rules(keywords: [], lineComments: [], blockComment: nil, quotes: [])
            }
        }
    }

    // MARK: - Scanner

    private static func isIdentifierStart(_ u: UInt16) -> Bool {
        (u >= 65 && u <= 90) || (u >= 97 && u <= 122) || u == 95 || u > 127
    }

    private static func isIdentifier(_ u: UInt16) -> Bool {
        isIdentifierStart(u) || (u >= 48 && u <= 57)
    }

    private static func isDigit(_ u: UInt16) -> Bool { u >= 48 && u <= 57 }

    private static func starts(_ units: [UInt16], at i: Int, with text: String) -> Bool {
        starts(units, at: i, with: Array(text.utf16))
    }

    private static func starts(_ units: [UInt16], at i: Int, with needle: [UInt16]) -> Bool {
        guard i + needle.count <= units.count else { return false }
        for k in 0..<needle.count where units[i + k] != needle[k] { return false }
        return true
    }

    private static func scan(_ units: [UInt16], rules: Rules) -> [Token] {
        var tokens: [Token] = []
        let n = units.count
        let newline: UInt16 = 10
        var i = 0
        var lineStart = true
        let quoteUnits = Set(rules.quotes.compactMap { $0.utf16.first })
        let lineComments = rules.lineComments.map { Array($0.utf16) }
        let blockComment = rules.blockComment.map { (Array($0.0.utf16), Array($0.1.utf16)) }
        while i < n {
            let u = units[i]
            if u == newline { lineStart = true; i += 1; continue }
            if u == 32 || u == 9 { i += 1; continue }
            let atLineStart = lineStart
            lineStart = false

            // Comments.
            if let block = blockComment, starts(units, at: i, with: block.0) {
                var j = i + block.0.count
                while j < n && !starts(units, at: j, with: block.1) { j += 1 }
                j = min(n, j + block.1.count)
                tokens.append(Token(range: i..<j, kind: .comment))
                i = j
                continue
            }
            if lineComments.contains(where: { starts(units, at: i, with: $0) }) {
                var j = i
                while j < n && units[j] != newline { j += 1 }
                tokens.append(Token(range: i..<j, kind: .comment))
                i = j
                continue
            }
            // Strings.
            if quoteUnits.contains(u) {
                // Python's triple-quoted strings run across lines.
                if rules.lineComments == ["#"], i + 2 < n, units[i + 1] == u, units[i + 2] == u {
                    var j = i + 3
                    while j + 2 < n && !(units[j] == u && units[j + 1] == u && units[j + 2] == u) { j += 1 }
                    j = min(n, j + 3)
                    tokens.append(Token(range: i..<j, kind: .string))
                    i = j
                    continue
                }
                var j = i + 1
                let multiline = u == 96 // `
                while j < n && units[j] != u && (multiline || units[j] != newline) {
                    if units[j] == 92 { j += 1 } // backslash
                    j += 1
                }
                j = min(n, j + 1)
                // A key in JSON or YAML: a string followed by ":".
                var k = j
                while k < n && (units[k] == 32 || units[k] == 9) { k += 1 }
                let isKey = rules.keysAreAttributes && k < n && units[k] == 58
                tokens.append(Token(range: i..<j, kind: isKey ? .attribute : .string))
                i = j
                continue
            }
            // Numbers, and "#fff" colors in CSS.
            if isDigit(u) || (rules.isCSS && u == 35 && i + 1 < n && isIdentifier(units[i + 1])) {
                var j = i + 1
                while j < n && (isIdentifier(units[j]) || units[j] == 46) { j += 1 }
                tokens.append(Token(range: i..<j, kind: .number))
                i = j
                continue
            }
            // Shell variables.
            if rules.isShell && u == 36 {
                var j = i + 1
                if j < n && units[j] == 123 { while j < n && units[j] != 125 { j += 1 }; j = min(n, j + 1) }
                else { while j < n && isIdentifier(units[j]) { j += 1 } }
                tokens.append(Token(range: i..<j, kind: .attribute))
                i = j
                continue
            }
            // Words, with "@" and "#" prefixes for attributes and directives.
            if isIdentifierStart(u) || u == 64 || u == 35 || (rules.isCSS && (u == 46 || u == 33)) {
                var j = i + 1
                while j < n && (isIdentifier(units[j]) || (rules.isCSS && units[j] == 45) || (rules.isYAML && units[j] == 45)) { j += 1 }
                let word = String(decoding: units[i..<j], as: UTF16.self)
                var k = j
                while k < n && (units[k] == 32 || units[k] == 9) { k += 1 }
                let beforeColon = k < n && units[k] == 58
                let key = rules.caseInsensitive ? word.lowercased() : word
                if rules.keywords.contains(key) {
                    tokens.append(Token(range: i..<j, kind: .keyword))
                } else if rules.isYAML && atLineStart && beforeColon {
                    tokens.append(Token(range: i..<j, kind: .attribute))
                } else if rules.isCSS && beforeColon && !(u == 46 || u == 35) {
                    tokens.append(Token(range: i..<j, kind: .attribute))
                } else if rules.isCSS && (u == 46 || u == 35) && word.count > 1 {
                    tokens.append(Token(range: i..<j, kind: .type))
                } else if u == 64 && word.count > 1 {
                    tokens.append(Token(range: i..<j, kind: .attribute))
                } else if rules.capitalizedTypes, let first = word.unicodeScalars.first, CharacterSet.uppercaseLetters.contains(first), word.count > 1 {
                    tokens.append(Token(range: i..<j, kind: .type))
                }
                i = j
                continue
            }
            i += 1
        }
        return tokens
    }

    /// HTML and XML: tags, attribute names, attribute values and comments.
    private static func markup(_ units: [UInt16]) -> [Token] {
        var tokens: [Token] = []
        let n = units.count
        var i = 0
        while i < n {
            if starts(units, at: i, with: "<!--") {
                var j = i + 4
                while j < n && !starts(units, at: j, with: "-->") { j += 1 }
                j = min(n, j + 3)
                tokens.append(Token(range: i..<j, kind: .comment))
                i = j
                continue
            }
            guard units[i] == 60 else { i += 1; continue } // <
            var j = i + 1
            if j < n && (units[j] == 47 || units[j] == 33 || units[j] == 63) { j += 1 } // / ! ?
            let nameStart = j
            while j < n && (isIdentifier(units[j]) || units[j] == 45 || units[j] == 58) { j += 1 }
            guard j > nameStart else { i += 1; continue }
            tokens.append(Token(range: i..<j, kind: .tag))
            // Attributes until ">".
            while j < n && units[j] != 62 {
                let u = units[j]
                if u == 34 || u == 39 {
                    var k = j + 1
                    while k < n && units[k] != u { k += 1 }
                    k = min(n, k + 1)
                    tokens.append(Token(range: j..<k, kind: .string))
                    j = k
                } else if isIdentifierStart(u) {
                    var k = j + 1
                    while k < n && (isIdentifier(units[k]) || units[k] == 45 || units[k] == 58) { k += 1 }
                    tokens.append(Token(range: j..<k, kind: .attribute))
                    j = k
                } else {
                    j += 1
                }
            }
            if j < n {
                tokens.append(Token(range: j..<(j + 1), kind: .tag))
                j += 1
            }
            i = j
        }
        return tokens
    }
}
