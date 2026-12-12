import Foundation

/// A formula read from LaTeX, ready to lay out. Covers what students write most: fractions,
/// powers and indices, roots, Greek letters, operators and arrows, sums and integrals,
/// `\text{}`, matrices-free brackets and `\left( … \right)`.
public indirect enum MathNode: Equatable, Sendable {
    /// A number, operator or punctuation, drawn upright.
    case symbol(String)
    /// A letter used as a variable, drawn in italics.
    case variable(String)
    /// Words inside `\text{}` or a function name like `sin`, drawn upright.
    case text(String)
    case row([MathNode])
    case fraction(MathNode, MathNode)
    case root(MathNode, index: MathNode?)
    case scripts(base: MathNode, sup: MathNode?, sub: MathNode?)
    /// A big operator (∑, ∫, ∏) with limits above and below.
    case bigOperator(String, upper: MathNode?, lower: MathNode?)
    /// Brackets that grow to fit what they hold.
    case fenced(open: String, close: String, MathNode)
    /// A mark over something: a bar, a vector arrow or a hat.
    case accent(String, MathNode)
}

public enum MathParser {
    /// Reads LaTeX into a formula. Anything it does not know is kept as plain text, so a
    /// typo never loses what was written.
    public static func parse(_ source: String) -> MathNode {
        var parser = Parser(tokens: tokenize(source))
        return parser.row(until: nil)
    }

    // MARK: Symbols

    static let greek: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "varepsilon": "ε",
        "zeta": "ζ", "eta": "η", "theta": "θ", "vartheta": "ϑ", "iota": "ι", "kappa": "κ",
        "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π", "rho": "ρ", "sigma": "σ",
        "tau": "τ", "upsilon": "υ", "phi": "φ", "varphi": "φ", "chi": "χ", "psi": "ψ",
        "omega": "ω", "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ",
        "Pi": "Π", "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
    ]

    static let symbols: [String: String] = [
        "pm": "±", "mp": "∓", "times": "×", "cdot": "·", "div": "÷", "ast": "∗",
        "leq": "≤", "le": "≤", "geq": "≥", "ge": "≥", "neq": "≠", "ne": "≠", "approx": "≈",
        "equiv": "≡", "sim": "∼", "simeq": "≃", "propto": "∝", "ll": "≪", "gg": "≫",
        "infty": "∞", "partial": "∂", "nabla": "∇", "degree": "°", "circ": "∘",
        "to": "→", "rightarrow": "→", "leftarrow": "←", "Rightarrow": "⇒", "Leftarrow": "⇐",
        "leftrightarrow": "↔", "Leftrightarrow": "⇔", "implies": "⇒", "iff": "⇔",
        "rightleftharpoons": "⇌", "uparrow": "↑", "downarrow": "↓", "mapsto": "↦",
        "in": "∈", "notin": "∉", "subset": "⊂", "subseteq": "⊆", "supset": "⊃", "cup": "∪",
        "cap": "∩", "emptyset": "∅", "forall": "∀", "exists": "∃", "neg": "¬", "land": "∧",
        "lor": "∨", "angle": "∠", "perp": "⊥", "parallel": "∥", "triangle": "△",
        "cdots": "⋯", "ldots": "…", "dots": "…", "vdots": "⋮", "prime": "′", "hbar": "ℏ",
        "ell": "ℓ", "Re": "ℜ", "Im": "ℑ", "aleph": "ℵ", "therefore": "∴", "because": "∵",
        "langle": "⟨", "rangle": "⟩", "lfloor": "⌊", "rfloor": "⌋", "lceil": "⌈", "rceil": "⌉",
        "{": "{", "}": "}", "%": "%", "$": "$", "&": "&", "#": "#", "_": "_",
        ",": "\u{2009}", ";": "\u{2005}", ":": "\u{2005}", "quad": "\u{2003}", "qquad": "\u{2003}\u{2003}",
        "!": "", " ": " ",
    ]

    static let bigOperators: [String: String] = [
        "sum": "∑", "prod": "∏", "int": "∫", "iint": "∬", "iiint": "∭", "oint": "∮",
        "bigcup": "⋃", "bigcap": "⋂", "coprod": "∐",
    ]

    /// Function names drawn upright, with limits under them for lim, max and min.
    public static let functions: Set<String> = [
        "sin", "cos", "tan", "cot", "sec", "csc", "arcsin", "arccos", "arctan", "sinh", "cosh",
        "tanh", "log", "ln", "lg", "exp", "lim", "max", "min", "sup", "inf", "det", "gcd", "deg",
        "dim", "arg", "ker", "mod",
    ]

    static let accents: [String: String] = [
        "bar": "‾", "overline": "‾", "vec": "→", "hat": "^", "widehat": "^", "tilde": "~",
        "dot": "˙", "ddot": "¨",
    ]

    static let fences: [String: String] = [
        "(": "(", ")": ")", "[": "[", "]": "]", "\\{": "{", "\\}": "}", "|": "|", "\\|": "‖",
        ".": "", "\\langle": "⟨", "\\rangle": "⟩", "\\lfloor": "⌊", "\\rfloor": "⌋",
        "\\lceil": "⌈", "\\rceil": "⌉",
    ]

    // MARK: Tokens

    enum Token: Equatable {
        case command(String)
        case char(Character)
        case open, close, sup, sub
        /// The literal contents of `\text{…}`, spaces included.
        case raw(String)
    }

    static let textCommands: Set<String> = ["text", "textrm", "mathrm", "operatorname", "mbox"]

    static func tokenize(_ source: String) -> [Token] {
        var tokens: [Token] = []
        var index = source.startIndex
        while index < source.endIndex {
            let character = source[index]
            switch character {
            case "\\":
                var next = source.index(after: index)
                guard next < source.endIndex else { index = next; continue }
                if source[next].isLetter {
                    var name = ""
                    while next < source.endIndex, source[next].isLetter {
                        name.append(source[next])
                        next = source.index(after: next)
                    }
                    tokens.append(.command(name))
                    // A space after a command name only ends it.
                    while next < source.endIndex, source[next] == " " { next = source.index(after: next) }
                    if textCommands.contains(name), next < source.endIndex, source[next] == "{" {
                        var depth = 0
                        var raw = ""
                        var cursor = next
                        while cursor < source.endIndex {
                            let c = source[cursor]
                            cursor = source.index(after: cursor)
                            if c == "{" { depth += 1; if depth == 1 { continue } }
                            if c == "}" { depth -= 1; if depth == 0 { break } }
                            raw.append(c)
                        }
                        tokens.append(.raw(raw))
                        next = cursor
                    }
                    index = next
                } else {
                    tokens.append(.command(String(source[next])))
                    index = source.index(after: next)
                }
                continue
            case "{": tokens.append(.open)
            case "}": tokens.append(.close)
            case "^": tokens.append(.sup)
            case "_": tokens.append(.sub)
            case " ", "\n", "\t": break
            default: tokens.append(.char(character))
            }
            index = source.index(after: index)
        }
        return tokens
    }

    struct Parser {
        let tokens: [Token]
        var position = 0

        init(tokens: [Token]) { self.tokens = tokens }

        var current: Token? { position < tokens.count ? tokens[position] : nil }

        /// Items up to `end` (a closing brace, `\right`, or the end).
        mutating func row(until end: Token?) -> MathNode {
            var items: [MathNode] = []
            while let token = current {
                if let end, token == end { break }
                if case .command("right") = token, end == .command("right") { break }
                if token == .close, end == nil { position += 1; continue }
                guard let atom = atom() else { continue }
                items.append(scripts(on: atom))
            }
            return items.count == 1 ? items[0] : .row(items)
        }

        /// Adds `^` and `_` that follow something.
        mutating func scripts(on base: MathNode) -> MathNode {
            var sup: MathNode?
            var sub: MathNode?
            while let token = current, token == .sup || token == .sub {
                position += 1
                let script = argument() ?? .symbol("")
                if token == .sup { sup = script } else { sub = script }
            }
            guard sup != nil || sub != nil else { return base }
            if case .bigOperator(let symbol, _, _) = base {
                return .bigOperator(symbol, upper: sup, lower: sub)
            }
            if case .text(let name) = base, ["lim", "max", "min", "sup", "inf"].contains(name), sup == nil {
                return .bigOperator(name, upper: nil, lower: sub)
            }
            return .scripts(base: base, sup: sup, sub: sub)
        }

        /// One braced group or a single item, for `\frac{a}{b}` or `x^2`.
        mutating func argument() -> MathNode? {
            guard let token = current else { return nil }
            if token == .open {
                position += 1
                let group = row(until: .close)
                if current == .close { position += 1 }
                return group
            }
            return atom()
        }

        mutating func atom() -> MathNode? {
            guard let token = current else { return nil }
            position += 1
            switch token {
            case .open:
                let group = row(until: .close)
                if current == .close { position += 1 }
                return group
            case .close, .sup, .sub:
                return nil
            case .raw(let text):
                return .text(text)
            case .char(let character):
                if character.isLetter { return .variable(String(character)) }
                if character.isNumber {
                    // Keep a whole number (with its decimal point) together.
                    var number = String(character)
                    while case .char(let next) = current, next.isNumber || (next == "." && number.last?.isNumber == true) {
                        number.append(next)
                        position += 1
                    }
                    return .symbol(number)
                }
                switch character {
                case "-": return .symbol("−")
                case "*": return .symbol("∗")
                case "'": return .symbol("′")
                default: return .symbol(String(character))
                }
            case .command(let name):
                return command(name)
            }
        }

        mutating func command(_ name: String) -> MathNode {
            switch name {
            case "frac", "dfrac", "tfrac":
                let top = argument() ?? .symbol("")
                let bottom = argument() ?? .symbol("")
                return .fraction(top, bottom)
            case "sqrt":
                var index: MathNode?
                if case .char("[") = current {
                    position += 1
                    var items: [MathNode] = []
                    while let token = current, token != .char("]") {
                        if let atom = atom() { items.append(atom) }
                    }
                    if current == .char("]") { position += 1 }
                    index = items.count == 1 ? items[0] : .row(items)
                }
                return .root(argument() ?? .symbol(""), index: index)
            case "text", "textrm", "mathrm", "operatorname", "mbox":
                return .text(rawGroup())
            case "mathbf", "boldsymbol", "mathit", "mathbb", "mathcal":
                let inner = argument() ?? .symbol("")
                if name == "mathbb", case .variable(let letter) = inner {
                    return .symbol(Self.doubleStruck[letter] ?? letter)
                }
                return inner
            case "left":
                let open = fence()
                let inner = row(until: .command("right"))
                var close = ""
                if current == .command("right") {
                    position += 1
                    close = fence()
                }
                return .fenced(open: open, close: close, inner)
            case "right":
                _ = fence()
                return .symbol("")
            case "binom":
                let top = argument() ?? .symbol("")
                let bottom = argument() ?? .symbol("")
                return .fenced(open: "(", close: ")", .fraction(top, bottom))
            default:
                if let letter = MathParser.greek[name] {
                    return name.first?.isUppercase == true ? .symbol(letter) : .variable(letter)
                }
                if let symbol = MathParser.symbols[name] { return .symbol(symbol) }
                if let big = MathParser.bigOperators[name] { return .bigOperator(big, upper: nil, lower: nil) }
                if MathParser.functions.contains(name) { return .text(name) }
                if let accent = MathParser.accents[name] { return .accent(accent, argument() ?? .symbol("")) }
                // Unknown: keep what was typed.
                return .text("\\" + name)
            }
        }

        /// The fence after `\left` or `\right`.
        mutating func fence() -> String {
            guard let token = current else { return "" }
            position += 1
            switch token {
            case .char(let character): return MathParser.fences[String(character)] ?? String(character)
            case .command(let name): return MathParser.fences["\\" + name] ?? MathParser.symbols[name] ?? ""
            default: return ""
            }
        }

        /// The literal text of a braced group, for `\text{…}`.
        mutating func rawGroup() -> String {
            if case .raw(let text) = current {
                position += 1
                return text
            }
            guard current == .open else {
                if case .char(let character) = current { position += 1; return String(character) }
                return ""
            }
            position += 1
            var text = ""
            var depth = 1
            while let token = current {
                position += 1
                switch token {
                case .open: depth += 1; text.append("{")
                case .close:
                    depth -= 1
                    if depth == 0 { return text }
                    text.append("}")
                case .char(let character): text.append(character)
                case .command(let name): text.append(MathParser.symbols[name] ?? MathParser.greek[name] ?? name)
                case .sup: text.append("^")
                case .sub: text.append("_")
                case .raw(let raw): text.append(raw)
                }
            }
            return text
        }

        static let doubleStruck: [String: String] = [
            "R": "ℝ", "N": "ℕ", "Z": "ℤ", "Q": "ℚ", "C": "ℂ", "P": "ℙ",
        ]
    }
}

extension MathNode {
    /// The formula as readable text, for VoiceOver and search: "x² + 1 over 2".
    public var spoken: String {
        switch self {
        case .symbol(let s), .variable(let s), .text(let s): s
        case .row(let items): items.map(\.spoken).joined(separator: " ")
        case .fraction(let top, let bottom): "(\(top.spoken)) / (\(bottom.spoken))"
        case .root(let inner, let index): index.map { "root \($0.spoken) of \(inner.spoken)" } ?? "√(\(inner.spoken))"
        case .scripts(let base, let sup, let sub):
            base.spoken + (sub.map { "_\($0.spoken)" } ?? "") + (sup.map { "^\($0.spoken)" } ?? "")
        case .bigOperator(let symbol, let upper, let lower):
            symbol + (lower.map { " from \($0.spoken)" } ?? "") + (upper.map { " to \($0.spoken)" } ?? "")
        case .fenced(let open, let close, let inner): open + inner.spoken + close
        case .accent(_, let inner): inner.spoken
        }
    }
}
