import Foundation

// Formulas of a database property: `if(prop("Grade") >= 5, "Pass", "Fail")`,
// `dateBetween(prop("Exam"), today(), "days")`. Read once into a tree, then worked out for
// each row with the row's values.

/// What a formula works out to.
public indirect enum FormulaValue: Equatable, Sendable {
    case empty
    case number(Double)
    case text(String)
    case bool(Bool)
    case date(Date)
    case list([FormulaValue])
    case error(FormulaError)

    public var isEmpty: Bool {
        switch self {
        case .empty: true
        case .text(let text): text.isEmpty
        case .list(let items): items.isEmpty
        default: false
        }
    }

    public var number: Double? {
        switch self {
        case .number(let number): number
        case .bool(let bool): bool ? 1 : 0
        case .text(let text): Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        default: nil
        }
    }

    public var date: Date? {
        if case .date(let date) = self { return date }
        return nil
    }

    public var error: FormulaError? {
        if case .error(let error) = self { return error }
        return nil
    }

    /// Whether the value counts as yes in `if`, `and`, `or` and `not`.
    public var isTruthy: Bool {
        switch self {
        case .empty, .error: false
        case .number(let number): number != 0
        case .text(let text): !text.isEmpty
        case .bool(let bool): bool
        case .date: true
        case .list(let items): !items.isEmpty
        }
    }

    /// The value as words: numbers with up to two decimals, dates as a short date (with the
    /// time when it isn't midnight), yes/no for booleans, lists joined by commas.
    public func display(locale: Locale = .current, calendar: Calendar = .current, yes: String = "✓", no: String = "") -> String {
        switch self {
        case .empty, .error: return ""
        case .number(let number): return Self.format(number, locale: locale)
        case .text(let text): return text
        case .bool(let bool): return bool ? yes : no
        case .date(let date):
            var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale, calendar: calendar)
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            if (parts.hour ?? 0) != 0 || (parts.minute ?? 0) != 0 {
                style = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale, calendar: calendar)
            }
            return date.formatted(style)
        case .list(let items):
            return items.map { $0.display(locale: locale, calendar: calendar, yes: yes, no: no) }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
        }
    }

    public static func format(_ number: Double, locale: Locale = .current) -> String {
        guard number.isFinite else { return number.isNaN ? "—" : (number > 0 ? "∞" : "-∞") }
        return number.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }
}

/// Why a formula can't be worked out.
public enum FormulaError: Error, Equatable, Sendable {
    case empty
    case unexpectedEnd
    case unexpected(String)
    case unclosedText
    case unknownFunction(String)
    case unknownProperty(String)
    case wrongArguments(String)
    case divisionByZero
    case notANumber(String)
    case unknownUnit(String)
    /// A formula that, through other formulas, uses itself.
    case circular(String)
}

/// A formula read into a tree.
public indirect enum FormulaNode: Equatable, Sendable {
    case literal(FormulaValue)
    case property(String)
    case call(String, [FormulaNode])
    case unary(String, FormulaNode)
    case binary(String, FormulaNode, FormulaNode)
    case conditional(FormulaNode, FormulaNode, FormulaNode)

    /// The names of the properties the formula reads.
    public var properties: Set<String> {
        switch self {
        case .literal: []
        case .property(let name): [name]
        case .call(_, let arguments): arguments.reduce(into: []) { $0.formUnion($1.properties) }
        case .unary(_, let node): node.properties
        case .binary(_, let left, let right): left.properties.union(right.properties)
        case .conditional(let a, let b, let c): a.properties.union(b.properties).union(c.properties)
        }
    }
}

/// What a formula can see while it's worked out.
public struct FormulaContext {
    /// The value of a property of the row by name; `nil` when there is no such property.
    public var property: (String) -> FormulaValue?
    public var now: Date
    public var calendar: Calendar
    public var locale: Locale

    public init(now: Date = .now, calendar: Calendar = .current, locale: Locale = .current, property: @escaping (String) -> FormulaValue?) {
        self.property = property
        self.now = now
        self.calendar = calendar
        self.locale = locale
    }
}

public enum Formula {
    /// Reads a formula into a tree.
    public static func parse(_ source: String) -> Result<FormulaNode, FormulaError> {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        do {
            var parser = Parser(tokens: try tokenize(trimmed))
            let node = try parser.expression()
            if let extra = parser.peek { throw FormulaError.unexpected(extra.text) }
            return .success(node)
        } catch let error as FormulaError {
            return .failure(error)
        } catch {
            return .failure(.unexpectedEnd)
        }
    }

    /// Works out a formula for one row.
    public static func evaluate(_ source: String, in context: FormulaContext) -> FormulaValue {
        switch parse(source) {
        case .success(let node): evaluate(node, in: context)
        case .failure(let error): .error(error)
        }
    }

    public static func evaluate(_ node: FormulaNode, in context: FormulaContext) -> FormulaValue {
        Evaluator(context: context).value(of: node)
    }

    /// A formula with every `prop("old")` turned into `prop("new")`, after a rename.
    public static func renaming(_ source: String, property old: String, to new: String) -> String {
        guard old != new else { return source }
        var result = source
        for (open, close) in quotes {
            result = result.replacingOccurrences(of: "\(open)\(old)\(close)", with: "\(open)\(new)\(close)")
        }
        return result
    }

    /// The functions a formula can use, for the editor's list.
    public static let functions: [String] = [
        "if", "ifs", "and", "or", "not", "empty", "length", "concat", "join", "contains", "replace", "replaceAll",
        "lower", "upper", "trim", "slice", "format", "toNumber", "round", "floor", "ceil", "abs", "sqrt", "pow",
        "mod", "min", "max", "sum", "average", "median", "now", "today", "dateAdd", "dateSubtract", "dateBetween",
        "year", "month", "day", "weekday", "hour", "minute", "formatDate",
    ]

    // MARK: Reading

    struct Token: Equatable {
        enum Kind: Equatable { case number(Double), text(String), name(String), symbol(String) }
        var kind: Kind
        var text: String
    }

    /// Straight and curly quotes (phones type curly ones).
    static let quotes: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("'", "'"), ("‘", "’"), ("«", "»")]

    static func tokenize(_ source: String) throws -> [Token] {
        var tokens: [Token] = []
        let characters = Array(source)
        var index = 0
        func at(_ offset: Int) -> Character? {
            index + offset < characters.count ? characters[index + offset] : nil
        }
        while index < characters.count {
            let c = characters[index]
            if c.isWhitespace || c.isNewline {
                index += 1
            } else if c.isNumber || (c == "." && at(1)?.isNumber == true) {
                var digits = ""
                while let d = at(0), d.isNumber || d == "." {
                    digits.append(d)
                    index += 1
                }
                guard let number = Double(digits) else { throw FormulaError.unexpected(digits) }
                tokens.append(Token(kind: .number(number), text: digits))
            } else if let close = quotes.first(where: { $0.0 == c })?.1 {
                index += 1
                var text = ""
                var closed = false
                while let d = at(0) {
                    index += 1
                    if d == "\\", let next = at(0) {
                        text.append(next)
                        index += 1
                    } else if d == close || (close == "”" && d == "\"") {
                        closed = true
                        break
                    } else {
                        text.append(d)
                    }
                }
                guard closed else { throw FormulaError.unclosedText }
                tokens.append(Token(kind: .text(text), text: text))
            } else if c.isLetter || c == "_" {
                var name = ""
                while let d = at(0), d.isLetter || d.isNumber || d == "_" {
                    name.append(d)
                    index += 1
                }
                tokens.append(Token(kind: .name(name), text: name))
            } else {
                let pair = String(c) + (at(1).map(String.init) ?? "")
                let symbol: String
                var length = 1
                switch pair {
                case "==", "!=", "<=", ">=", "&&", "||", "<>":
                    symbol = pair == "<>" ? "!=" : pair
                    length = 2
                default:
                    switch c {
                    case "≤": symbol = "<="
                    case "≥": symbol = ">="
                    case "≠": symbol = "!="
                    case "×": symbol = "*"
                    case "÷": symbol = "/"
                    case "−": symbol = "-"
                    case "=": symbol = "=="
                    case ";": symbol = ","
                    case "+", "-", "*", "/", "%", "^", "<", ">", "!", "?", ":", "(", ")", ",": symbol = String(c)
                    default: throw FormulaError.unexpected(String(c))
                    }
                }
                index += length
                tokens.append(Token(kind: .symbol(symbol), text: symbol))
            }
        }
        return tokens
    }

    struct Parser {
        var tokens: [Token]
        var position = 0

        var peek: Token? { position < tokens.count ? tokens[position] : nil }

        mutating func next() throws -> Token {
            guard let token = peek else { throw FormulaError.unexpectedEnd }
            position += 1
            return token
        }

        mutating func take(_ symbol: String) -> Bool {
            if peek?.kind == .symbol(symbol) {
                position += 1
                return true
            }
            return false
        }

        mutating func takeWord(_ words: Set<String>) -> Bool {
            if case .name(let name)? = peek?.kind, words.contains(name.lowercased()) {
                position += 1
                return true
            }
            return false
        }

        mutating func expect(_ symbol: String) throws {
            guard take(symbol) else {
                if let token = peek { throw FormulaError.unexpected(token.text) }
                throw FormulaError.unexpectedEnd
            }
        }

        mutating func expression() throws -> FormulaNode {
            let condition = try or()
            guard take("?") else { return condition }
            let yes = try expression()
            try expect(":")
            let no = try expression()
            return .conditional(condition, yes, no)
        }

        mutating func or() throws -> FormulaNode {
            var node = try and()
            while take("||") || takeWord(["or", "o"]) {
                node = .binary("or", node, try and())
            }
            return node
        }

        mutating func and() throws -> FormulaNode {
            var node = try equality()
            while take("&&") || takeWord(["and", "y"]) {
                node = .binary("and", node, try equality())
            }
            return node
        }

        mutating func equality() throws -> FormulaNode {
            var node = try comparison()
            while true {
                if take("==") { node = .binary("==", node, try comparison()) }
                else if take("!=") { node = .binary("!=", node, try comparison()) }
                else { return node }
            }
        }

        mutating func comparison() throws -> FormulaNode {
            var node = try additive()
            while true {
                if take("<=") { node = .binary("<=", node, try additive()) }
                else if take(">=") { node = .binary(">=", node, try additive()) }
                else if take("<") { node = .binary("<", node, try additive()) }
                else if take(">") { node = .binary(">", node, try additive()) }
                else { return node }
            }
        }

        mutating func additive() throws -> FormulaNode {
            var node = try multiplicative()
            while true {
                if take("+") { node = .binary("+", node, try multiplicative()) }
                else if take("-") { node = .binary("-", node, try multiplicative()) }
                else { return node }
            }
        }

        mutating func multiplicative() throws -> FormulaNode {
            var node = try power()
            while true {
                if take("*") { node = .binary("*", node, try power()) }
                else if take("/") { node = .binary("/", node, try power()) }
                else if take("%") { node = .binary("%", node, try power()) }
                else { return node }
            }
        }

        mutating func power() throws -> FormulaNode {
            let base = try unary()
            if take("^") { return .binary("^", base, try power()) }
            return base
        }

        mutating func unary() throws -> FormulaNode {
            if take("-") { return .unary("-", try unary()) }
            if take("+") { return try unary() }
            if take("!") || takeWord(["not", "no"]) { return .unary("not", try unary()) }
            return try primary()
        }

        mutating func primary() throws -> FormulaNode {
            let token = try next()
            switch token.kind {
            case .number(let number):
                return .literal(.number(number))
            case .text(let text):
                return .literal(.text(text))
            case .symbol("("):
                let node = try expression()
                try expect(")")
                return node
            case .symbol(let symbol):
                throw FormulaError.unexpected(symbol)
            case .name(let name):
                let lower = name.lowercased()
                if take("(") {
                    var arguments: [FormulaNode] = []
                    if !take(")") {
                        repeat { arguments.append(try expression()) } while take(",")
                        try expect(")")
                    }
                    if lower == "prop" {
                        guard arguments.count == 1, case .literal(.text(let property)) = arguments[0] else {
                            throw FormulaError.wrongArguments("prop")
                        }
                        return .property(property)
                    }
                    return .call(lower, arguments)
                }
                switch lower {
                case "true", "verdadero": return .literal(.bool(true))
                case "false", "falso": return .literal(.bool(false))
                case "pi": return .literal(.number(.pi))
                case "e": return .literal(.number(M_E))
                default: throw FormulaError.unknownFunction(name)
                }
            }
        }
    }
}

// MARK: - Working out

private struct Evaluator {
    let context: FormulaContext
    var calendar: Calendar { context.calendar }

    func value(of node: FormulaNode) -> FormulaValue {
        switch node {
        case .literal(let value):
            return value
        case .property(let name):
            return context.property(name) ?? .error(.unknownProperty(name))
        case .conditional(let condition, let yes, let no):
            let test = value(of: condition)
            if test.error != nil { return test }
            return value(of: test.isTruthy ? yes : no)
        case .unary(let op, let node):
            let operand = value(of: node)
            if operand.error != nil { return operand }
            if op == "not" { return .bool(!operand.isTruthy) }
            guard let number = operand.number else { return operand.isEmpty ? .empty : .error(.notANumber("-")) }
            return .number(-number)
        case .binary(let op, let left, let right):
            return binary(op, left, right)
        case .call(let name, let arguments):
            return call(name, arguments)
        }
    }

    private func binary(_ op: String, _ leftNode: FormulaNode, _ rightNode: FormulaNode) -> FormulaValue {
        let left = value(of: leftNode)
        if left.error != nil { return left }
        // `and` and `or` stop as soon as the answer is known.
        if op == "and", !left.isTruthy { return .bool(false) }
        if op == "or", left.isTruthy { return .bool(true) }
        let right = value(of: rightNode)
        if right.error != nil { return right }
        switch op {
        case "and", "or":
            return .bool(right.isTruthy)
        case "+":
            if case .list(let a) = left, case .list(let b) = right { return .list(a + b) }
            if case .text = left { return .text(text(left) + text(right)) }
            if case .text = right { return .text(text(left) + text(right)) }
            if left.isEmpty && right.isEmpty { return .empty }
            return arithmetic(op, left, right)
        case "-", "*", "/", "%", "^":
            if left.isEmpty && right.isEmpty { return .empty }
            return arithmetic(op, left, right)
        case "==": return .bool(compare(left, right) == .orderedSame)
        case "!=": return .bool(compare(left, right) != .orderedSame)
        case "<": return .bool(compare(left, right) == .orderedAscending)
        case ">": return .bool(compare(left, right) == .orderedDescending)
        case "<=": return .bool(compare(left, right) != .orderedDescending)
        case ">=": return .bool(compare(left, right) != .orderedAscending)
        default: return .error(.unexpected(op))
        }
    }

    private func arithmetic(_ op: String, _ left: FormulaValue, _ right: FormulaValue) -> FormulaValue {
        // A blank counts as 0, so a missing grade doesn't break a sum.
        guard let a = left.isEmpty ? 0 : left.number else { return .error(.notANumber(op)) }
        guard let b = right.isEmpty ? 0 : right.number else { return .error(.notANumber(op)) }
        switch op {
        case "+": return .number(a + b)
        case "-": return .number(a - b)
        case "*": return .number(a * b)
        case "/": return b == 0 ? .error(.divisionByZero) : .number(a / b)
        case "%": return b == 0 ? .error(.divisionByZero) : .number(a.truncatingRemainder(dividingBy: b))
        default: return .number(pow(a, b))
        }
    }

    /// Orders two values: numbers by size, dates by time, words ignoring case and accents.
    private func compare(_ left: FormulaValue, _ right: FormulaValue) -> ComparisonResult {
        switch (left, right) {
        case (.date(let a), .date(let b)):
            return a == b ? .orderedSame : (a < b ? .orderedAscending : .orderedDescending)
        case (.bool(let a), .bool(let b)):
            return a == b ? .orderedSame : (a ? .orderedDescending : .orderedAscending)
        case (.empty, _), (_, .empty):
            if left.isEmpty && right.isEmpty { return .orderedSame }
        default:
            break
        }
        if case .text = left, case .text = right {
            return text(left).compare(text(right), options: [.caseInsensitive, .diacriticInsensitive, .numeric])
        }
        if let a = left.number, let b = right.number {
            return a == b ? .orderedSame : (a < b ? .orderedAscending : .orderedDescending)
        }
        return text(left).compare(text(right), options: [.caseInsensitive, .diacriticInsensitive, .numeric])
    }

    private func text(_ value: FormulaValue) -> String {
        value.display(locale: context.locale, calendar: calendar, yes: "true", no: "false")
    }

    // MARK: Functions

    private func call(_ name: String, _ nodes: [FormulaNode]) -> FormulaValue {
        // Functions that only work out the arguments they need.
        switch name {
        case "if", "si":
            guard nodes.count == 2 || nodes.count == 3 else { return .error(.wrongArguments(name)) }
            let test = value(of: nodes[0])
            if test.error != nil { return test }
            if test.isTruthy { return value(of: nodes[1]) }
            return nodes.count == 3 ? value(of: nodes[2]) : .empty
        case "ifs":
            guard nodes.count >= 2 else { return .error(.wrongArguments(name)) }
            var index = 0
            while index + 1 < nodes.count {
                let test = value(of: nodes[index])
                if test.error != nil { return test }
                if test.isTruthy { return value(of: nodes[index + 1]) }
                index += 2
            }
            return index < nodes.count ? value(of: nodes[index]) : .empty
        case "and":
            for node in nodes {
                let item = value(of: node)
                if item.error != nil { return item }
                if !item.isTruthy { return .bool(false) }
            }
            return .bool(true)
        case "or":
            for node in nodes {
                let item = value(of: node)
                if item.error != nil { return item }
                if item.isTruthy { return .bool(true) }
            }
            return .bool(false)
        default:
            break
        }
        let arguments = nodes.map(value(of:))
        if let failed = arguments.first(where: { $0.error != nil }) { return failed }
        func count(_ allowed: ClosedRange<Int>) -> Bool { allowed.contains(arguments.count) }
        func number(_ index: Int) -> Double? {
            guard index < arguments.count else { return nil }
            return arguments[index].isEmpty ? nil : arguments[index].number
        }
        func string(_ index: Int) -> String { index < arguments.count ? text(arguments[index]) : "" }
        let wrong = FormulaValue.error(.wrongArguments(name))

        switch name {
        case "not":
            return count(1...1) ? .bool(!arguments[0].isTruthy) : wrong
        case "empty":
            return count(1...1) ? .bool(arguments[0].isEmpty) : wrong
        case "length":
            guard count(1...1) else { return wrong }
            if case .list(let items) = arguments[0] { return .number(Double(items.count)) }
            return .number(Double(string(0).count))
        case "concat":
            if arguments.allSatisfy({ if case .list = $0 { true } else { false } }), !arguments.isEmpty {
                return .list(flatten(arguments))
            }
            return .text(arguments.map(text).joined())
        case "join":
            guard arguments.count >= 2 else { return wrong }
            let separator = string(arguments.count - 1)
            return .text(flatten(Array(arguments.dropLast())).map(text).filter { !$0.isEmpty }.joined(separator: separator))
        case "contains":
            guard count(2...2) else { return wrong }
            if case .list(let items) = arguments[0] {
                return .bool(items.contains { compare($0, arguments[1]) == .orderedSame })
            }
            let needle = string(1)
            return .bool(needle.isEmpty || string(0).range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
        case "replace", "replaceall":
            guard count(3...3) else { return wrong }
            let source = string(0), find = string(1), with = string(2)
            guard !find.isEmpty else { return .text(source) }
            if name == "replaceall" { return .text(source.replacingOccurrences(of: find, with: with)) }
            guard let range = source.range(of: find) else { return .text(source) }
            return .text(source.replacingCharacters(in: range, with: with))
        case "lower":
            return count(1...1) ? .text(string(0).lowercased()) : wrong
        case "upper":
            return count(1...1) ? .text(string(0).uppercased()) : wrong
        case "trim":
            return count(1...1) ? .text(string(0).trimmingCharacters(in: .whitespacesAndNewlines)) : wrong
        case "slice", "substring":
            guard count(2...3), let start = number(1) else { return wrong }
            let characters = Array(string(0))
            let from = max(0, min(Int(start), characters.count))
            let to = max(from, min(number(2).map(Int.init) ?? characters.count, characters.count))
            return .text(String(characters[from..<to]))
        case "format", "totext":
            return count(1...1) ? .text(text(arguments[0])) : wrong
        case "tonumber":
            guard count(1...1) else { return wrong }
            if case .date(let date) = arguments[0] { return .number(date.timeIntervalSince1970 * 1000) }
            return arguments[0].number.map(FormulaValue.number) ?? .empty
        case "round":
            guard count(1...2) else { return wrong }
            guard let value = number(0) else { return .empty }
            let places = pow(10, (number(1) ?? 0).rounded())
            return .number((value * places).rounded() / places)
        case "floor", "ceil", "abs", "sqrt", "ln", "log10", "exp", "sign":
            guard count(1...1) else { return wrong }
            guard let value = number(0) else { return arguments[0].isEmpty ? .empty : .error(.notANumber(name)) }
            switch name {
            case "floor": return .number(value.rounded(.down))
            case "ceil": return .number(value.rounded(.up))
            case "abs": return .number(abs(value))
            case "sqrt": return value < 0 ? .error(.notANumber(name)) : .number(value.squareRoot())
            case "ln": return value <= 0 ? .error(.notANumber(name)) : .number(log(value))
            case "log10": return value <= 0 ? .error(.notANumber(name)) : .number(log10(value))
            case "exp": return .number(exp(value))
            default: return .number(value > 0 ? 1 : (value < 0 ? -1 : 0))
            }
        case "pow":
            guard count(2...2), let base = number(0), let exponent = number(1) else { return wrong }
            return .number(pow(base, exponent))
        case "mod":
            guard count(2...2), let a = number(0), let b = number(1) else { return wrong }
            return b == 0 ? .error(.divisionByZero) : .number(a.truncatingRemainder(dividingBy: b))
        case "min", "max", "sum", "average", "mean", "median":
            let numbers = flatten(arguments).compactMap { $0.isEmpty ? nil : $0.number }
            if name == "sum" { return .number(numbers.reduce(0, +)) }
            guard !numbers.isEmpty else { return .empty }
            switch name {
            case "min": return .number(numbers.min()!)
            case "max": return .number(numbers.max()!)
            case "median":
                let sorted = numbers.sorted()
                let middle = sorted.count / 2
                return .number(sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle])
            default: return .number(numbers.reduce(0, +) / Double(numbers.count))
            }
        case "now":
            return count(0...0) ? .date(context.now) : wrong
        case "today":
            return count(0...0) ? .date(calendar.startOfDay(for: context.now)) : wrong
        case "dateadd", "datesubtract":
            guard count(3...3) else { return wrong }
            guard case .date(let date) = arguments[0] else { return arguments[0].isEmpty ? .empty : wrong }
            guard let amount = number(1) else { return wrong }
            guard let unit = DateUnit(string(2)) else { return .error(.unknownUnit(string(2))) }
            let signed = Int(amount.rounded()) * (name == "datesubtract" ? -1 : 1)
            return calendar.date(byAdding: unit.component, value: signed * unit.multiplier, to: date).map(FormulaValue.date) ?? .empty
        case "datebetween":
            guard count(3...3) else { return wrong }
            guard case .date(let a) = arguments[0], case .date(let b) = arguments[1] else {
                return arguments[0].isEmpty || arguments[1].isEmpty ? .empty : wrong
            }
            guard let unit = DateUnit(string(2)) else { return .error(.unknownUnit(string(2))) }
            // Whole days and longer count calendar days, so "tomorrow" is 1 at any hour.
            let from = unit.isDayOrLonger ? calendar.startOfDay(for: b) : b
            let to = unit.isDayOrLonger ? calendar.startOfDay(for: a) : a
            let difference = calendar.dateComponents([unit.component], from: from, to: to).value(for: unit.component) ?? 0
            return .number(Double(difference / unit.multiplier))
        case "year", "month", "day", "weekday", "hour", "minute":
            guard count(1...1) else { return wrong }
            guard case .date(let date) = arguments[0] else { return arguments[0].isEmpty ? .empty : wrong }
            switch name {
            case "year": return .number(Double(calendar.component(.year, from: date)))
            case "month": return .number(Double(calendar.component(.month, from: date)))
            case "day": return .number(Double(calendar.component(.day, from: date)))
            case "hour": return .number(Double(calendar.component(.hour, from: date)))
            case "minute": return .number(Double(calendar.component(.minute, from: date)))
            default:
                // 1 is Monday, 7 is Sunday, wherever the week starts.
                let weekday = calendar.component(.weekday, from: date)
                return .number(Double((weekday + 5) % 7 + 1))
            }
        case "formatdate":
            guard count(1...2) else { return wrong }
            guard case .date(let date) = arguments[0] else { return arguments[0].isEmpty ? .empty : wrong }
            guard arguments.count == 2 else { return .text(text(arguments[0])) }
            let formatter = DateFormatter()
            formatter.locale = context.locale
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = string(1)
            return .text(formatter.string(from: date))
        default:
            return .error(.unknownFunction(name))
        }
    }

    private func flatten(_ values: [FormulaValue]) -> [FormulaValue] {
        values.flatMap { value -> [FormulaValue] in
            if case .list(let items) = value { return flatten(items) }
            return [value]
        }
    }
}

/// A unit of time named in `dateAdd` or `dateBetween`, in English or Spanish.
private struct DateUnit {
    var component: Calendar.Component
    var multiplier = 1
    var isDayOrLonger = true

    init?(_ name: String) {
        var word = name.lowercased().folding(options: .diacriticInsensitive, locale: nil).trimmingCharacters(in: .whitespaces)
        if word.hasSuffix("es"), ["meses", "trimestres"].contains(word) { word.removeLast(2) }
        else if word.hasSuffix("s") { word.removeLast() }
        switch word {
        case "year", "ano": component = .year
        case "quarter", "trimestre": component = .month; multiplier = 3
        case "month", "mes": component = .month
        case "week", "semana": component = .day; multiplier = 7
        case "day", "dia": component = .day
        case "hour", "hora": component = .hour; isDayOrLonger = false
        case "minute", "minuto": component = .minute; isDayOrLonger = false
        default: return nil
        }
    }
}
