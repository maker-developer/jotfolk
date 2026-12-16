import Foundation

/// A map of a project's code: the types and functions each file declares, and which files use
/// which. The assistant reads this map instead of every file, so a big project costs few
/// tokens; the project panel shows the same numbers. No AI: plain pattern matching, per
/// language, good enough to find declarations in ordinary code.
public struct ProjectIndex: Sendable, Equatable {
    public struct Symbol: Sendable, Hashable {
        public enum Kind: String, Sendable, Hashable {
            case type, function, `extension`, heading
        }
        public var name: String
        /// What it is, as the language writes it: "struct", "class", "func", "def", "#".
        public var keyword: String
        public var kind: Kind
        /// 1-based.
        public var line: Int

        public init(name: String, keyword: String, kind: Kind, line: Int) {
            self.name = name
            self.keyword = keyword
            self.kind = kind
            self.line = line
        }

        /// "struct ContentView", "func add", "init?", "# Cómo abrirlo".
        public var signature: String { name.hasPrefix(keyword) ? name : "\(keyword) \(name)" }
    }

    public struct File: Sendable, Equatable {
        public var path: String
        public var lines: Int
        public var symbols: [Symbol]
        /// Other files of the project whose types this one uses.
        public var uses: [String]
    }

    public var files: [File]

    /// Indexes a project's text files: (path, text, language).
    public init(files input: [(path: String, text: String, language: CodeLanguage?)]) {
        var files = input.map { item in
            File(path: item.path, lines: Self.lineCount(item.text), symbols: Self.symbols(in: item.text, language: item.language, path: item.path), uses: [])
        }
        // Who declares each type, to link the files that use it.
        var owners: [String: String] = [:]
        for file in files {
            for symbol in file.symbols where symbol.kind == .type {
                owners[symbol.name] = owners[symbol.name] ?? file.path
            }
        }
        for index in files.indices where input[index].language != nil && input[index].language != .plain {
            let identifiers = Self.identifiers(in: input[index].text)
            let path = files[index].path
            let used = Set(identifiers.compactMap { owners[$0] }).subtracting([path])
            files[index].uses = used.sorted()
        }
        self.files = files
    }

    public var totalLines: Int { files.reduce(0) { $0 + $1.lines } }
    public var symbolCount: Int { files.reduce(0) { $0 + $1.symbols.filter { $0.kind != .heading }.count } }

    /// The index as lines for the model: one file per line, its size, what it declares and
    /// what it uses.
    public func outline(maxSymbolsPerFile: Int = 14) -> String {
        files.map { file in
            var line = "\(file.path) — \(file.lines) line\(file.lines == 1 ? "" : "s")"
            let symbols = file.symbols.prefix(maxSymbolsPerFile).map { "\($0.signature) (L\($0.line))" }
            if !symbols.isEmpty {
                line += ": " + symbols.joined(separator: ", ")
                if file.symbols.count > maxSymbolsPerFile { line += ", … \(file.symbols.count - maxSymbolsPerFile) more" }
            }
            if !file.uses.isEmpty { line += " · uses " + file.uses.joined(separator: ", ") }
            return line
        }
        .joined(separator: "\n")
    }

    // MARK: - Reading code

    public static func lineCount(_ text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        var count = 1
        for character in text.utf8 where character == UInt8(ascii: "\n") { count += 1 }
        // A final newline doesn't start a line of its own.
        if text.hasSuffix("\n") { count -= 1 }
        return count
    }

    /// NSRegularExpression is safe to share between threads, and the patterns never change.
    struct Rule: @unchecked Sendable {
        let regex: NSRegularExpression
        /// Capture group of the keyword and of the name.
        let keyword: Int
        let name: Int
        let kind: @Sendable (String) -> Symbol.Kind
    }

    private static func rule(_ pattern: String, keyword: Int = 1, name: Int = 2, kind: @escaping @Sendable (String) -> Symbol.Kind) -> Rule {
        // The patterns are constants: a typo shows up in the tests at once.
        Rule(regex: try! NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]), keyword: keyword, name: name, kind: kind)
    }

    private static let typeWords: Set<String> = [
        "struct", "class", "enum", "protocol", "actor", "interface", "type", "trait", "module", "object", "record", "typealias", "impl",
    ]
    private static func kindOf(_ keyword: String) -> Symbol.Kind {
        if keyword == "extension" { return .extension }
        return typeWords.contains(keyword) || keyword.hasSuffix("class") ? .type : .function
    }

    private static let swiftRule = rule(
        #"^[ \t]*(?:@[\w.]+(?:\([^)\n]*\))?[ \t]+)*(?:(?:public|private|fileprivate|internal|open|package|final|static|class|override|mutating|nonmutating|nonisolated|indirect|convenience|required|dynamic|lazy|weak|unowned)(?:\([^)\n]*\))?[ \t]+)*(struct|class|enum|protocol|actor|extension|func|typealias|init)\b[ \t]*([A-Za-z_][\w.]*|\??)"#,
        kind: { kindOf($0) }
    )
    private static let pythonRule = rule(#"^[ \t]*(class|def|async def)[ \t]+([A-Za-z_]\w*)"#) { $0 == "class" ? .type : .function }
    private static let scriptRules = [
        rule(#"^[ \t]*(?:export[ \t]+)?(?:default[ \t]+)?(?:declare[ \t]+)?(?:abstract[ \t]+)?(?:async[ \t]+)?(function\*?|class|interface|type|enum)[ \t]+([A-Za-z_$][\w$]*)"#) { kindOf($0.replacingOccurrences(of: "*", with: "")) },
        rule(#"^[ \t]*(?:export[ \t]+)?(const|let|var)[ \t]+([A-Za-z_$][\w$]*)[ \t]*=[ \t]*(?:async[ \t]*)?(?:\([^)\n]*\)|[A-Za-z_$][\w$]*)[ \t]*=>"#) { _ in .function },
    ]
    private static let jvmRule = rule(
        #"^[ \t]*(?:(?:public|private|protected|internal|static|final|abstract|open|data|sealed|override|suspend|inline|partial|async|virtual|readonly)[ \t]+)*(class|interface|enum|record|object|fun|struct)[ \t]+([A-Za-z_]\w*)"#,
        kind: { kindOf($0) }
    )
    private static let goRules = [
        rule(#"^(func)[ \t]+(?:\([^)\n]*\)[ \t]*)?([A-Za-z_]\w*)"#) { _ in .function },
        rule(#"^(type)[ \t]+([A-Za-z_]\w*)"#) { _ in .type },
    ]
    private static let rustRule = rule(#"^[ \t]*(?:pub(?:\([^)\n]*\))?[ \t]+)?(?:async[ \t]+)?(?:unsafe[ \t]+)?(fn|struct|enum|trait|impl|mod|type)[ \t]+(?:<[^>\n]*>[ \t]*)?([A-Za-z_]\w*)"#, kind: { kindOf($0) })
    private static let rubyRule = rule(#"^[ \t]*(class|module|def)[ \t]+((?:self\.)?[A-Za-z_]\w*[?!=]?)"#, kind: { kindOf($0) })
    private static let phpRule = rule(#"^[ \t]*(?:(?:public|private|protected|static|abstract|final)[ \t]+)*(function|class|interface|trait|enum)[ \t]+([A-Za-z_]\w*)"#, kind: { kindOf($0) })
    private static let cRule = rule(#"^(?:typedef[ \t]+)?(struct|enum|class|union)[ \t]+([A-Za-z_]\w*)"#, kind: { kindOf($0) })
    private static let headingRule = rule(#"^(#{1,3})[ \t]+(.+?)[ \t]*#*[ \t]*$"#) { _ in .heading }

    private static func rules(for language: CodeLanguage?, path: String) -> [Rule] {
        if language == nil {
            // Markdown: its headings are its outline.
            return path.lowercased().hasSuffix(".md") || path.lowercased().hasSuffix(".markdown") || !path.contains(".") ? [headingRule] : []
        }
        switch language! {
        case .swift: return [swiftRule]
        case .python: return [pythonRule]
        case .javascript, .typescript: return scriptRules
        case .java, .kotlin, .csharp: return [jvmRule]
        case .go: return goRules
        case .rust: return [rustRule]
        case .ruby: return [rubyRule]
        case .php: return [phpRule]
        case .c, .cpp: return [cRule]
        default: return []
        }
    }

    public static func symbols(in text: String, language: CodeLanguage?, path: String = "") -> [Symbol] {
        let rules = rules(for: language, path: path)
        guard !rules.isEmpty, !text.isEmpty else { return [] }
        let ns = text as NSString
        var found: [(location: Int, symbol: Symbol)] = []
        // Line starts, to turn a match's location into a line number.
        var starts: [Int] = [0]
        for (offset, unit) in text.utf16.enumerated() where unit == 10 { starts.append(offset + 1) }
        func line(at location: Int) -> Int {
            var low = 0, high = starts.count - 1
            while low < high {
                let mid = (low + high + 1) / 2
                if starts[mid] <= location { low = mid } else { high = mid - 1 }
            }
            return low + 1
        }
        let comments = commentRanges(in: text, language: language)
        for rule in rules {
            for match in rule.regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if comments.contains(where: { NSLocationInRange(match.range.location, $0) }) { continue }
                let keyword = ns.substring(with: match.range(at: rule.keyword)).trimmingCharacters(in: .whitespaces)
                var name = match.range(at: rule.name).location == NSNotFound ? "" : ns.substring(with: match.range(at: rule.name))
                if language == .swift, keyword == "init" { name = name.isEmpty ? "init" : "init" + name }
                guard !name.isEmpty else { continue }
                let kind = rule.kind(keyword)
                let shown = kind == .heading ? String(repeating: "#", count: keyword.count) : keyword
                found.append((match.range.location, Symbol(name: name, keyword: shown, kind: kind, line: line(at: match.range.location))))
            }
        }
        return found.sorted { $0.location < $1.location }.map(\.symbol)
    }

    /// Where comments are, so a function in a comment isn't counted. Line comments (`//`, `#`)
    /// and block comments (`/* */`); strings are rare enough in declarations to ignore.
    private static func commentRanges(in text: String, language: CodeLanguage?) -> [NSRange] {
        guard let language else { return [] }
        let patterns: [String]
        switch language {
        case .python, .ruby, .shell, .yaml:
            patterns = [#"#[^\n]*"#, #"(?s)\"\"\".*?\"\"\""#]
        case .swift, .javascript, .typescript, .java, .kotlin, .c, .cpp, .csharp, .go, .rust, .php, .css:
            patterns = [#"//[^\n]*"#, #"(?s)/\*.*?\*/"#]
        default:
            patterns = []
        }
        let ns = text as NSString
        return patterns.flatMap { pattern -> [NSRange] in
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
            return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range)
        }
    }

    /// The capitalized words a file mentions: the types it may use.
    private static func identifiers(in text: String) -> Set<String> {
        var words = Set<String>()
        var current = ""
        for character in text {
            if character.isLetter || character.isNumber || character == "_" {
                current.append(character)
            } else {
                if let first = current.first, first.isUppercase { words.insert(current) }
                current = ""
            }
        }
        if let first = current.first, first.isUppercase { words.insert(current) }
        return words
    }
}
