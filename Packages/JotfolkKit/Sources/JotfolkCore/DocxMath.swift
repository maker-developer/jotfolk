import Foundation

/// Word's formulas (OMML), told in LaTeX or, in the middle of a sentence, in signs anyone can read.
struct DocxMath {
    private typealias Node = Docx.Node
    private let isLatex: Bool

    static func latex(_ node: Docx.Node) -> String { tidy(DocxMath(isLatex: true).row(node.children, 0)) }
    static func plain(_ node: Docx.Node) -> String { DocxMath(isLatex: false).row(node.children, 0).trimmingCharacters(in: .whitespaces) }

    private func row(_ nodes: [Node], _ depth: Int) -> String {
        guard depth < 24 else { return "" }
        return nodes.reduce(into: "") { Self.join(&$0, piece($1, depth + 1)) }
    }

    /// A command ends at the first thing that isn't a letter: a letter after it needs a space.
    private static func join(_ out: inout String, _ next: String) {
        if let first = next.first, first.isLetter, let slash = out.lastIndex(of: "\\"), slash < out.index(before: out.endIndex), out[out.index(after: slash)...].allSatisfy(\.isLetter) { out += " " }
        out += next
    }

    private static func tidy(_ text: String) -> String {
        text.replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    private func part(_ node: Node, _ name: String, _ depth: Int) -> String { row(node.child(name)?.children ?? [], depth) }

    private func piece(_ node: Node, _ depth: Int) -> String {
        switch node.name {
        case "r": return run(node)
        case "f":
            let top = part(node, "num", depth), bottom = part(node, "den", depth)
            if node.child("fPr", "type")?.w() == "noBar" { return isLatex ? "\\binom{\(top)}{\(bottom)}" : "(\(top) \(bottom))" }
            return isLatex ? "\\frac{\(top)}{\(bottom)}" : Self.grouped(top) + "/" + Self.grouped(bottom)
        case "sSup": return base(node, depth) + above(part(node, "sup", depth))
        case "sSub": return base(node, depth) + below(part(node, "sub", depth))
        case "sSubSup": return base(node, depth) + below(part(node, "sub", depth)) + above(part(node, "sup", depth))
        case "sPre": return (isLatex ? "{}" : "") + below(part(node, "sub", depth)) + above(part(node, "sup", depth)) + part(node, "e", depth)
        case "rad":
            let inside = part(node, "e", depth), degree = part(node, "deg", depth), isSquare = degree.isEmpty || node.child("radPr", "degHide")?.wIsOn == true
            if isLatex { return "\\sqrt\(isSquare ? "" : "[\(degree)]"){\(inside)}" }
            return (isSquare ? "" : Self.raised(degree) ?? "\(degree)") + "√" + Self.grouped(inside)
        case "nary":
            let facts = node.child("naryPr"), sign = facts?.child("chr")?.w() ?? "∫"
            let low = facts?.child("subHide")?.wIsOn == true ? "" : part(node, "sub", depth), high = facts?.child("supHide")?.wIsOn == true ? "" : part(node, "sup", depth)
            var out = isLatex ? Self.commands[sign] ?? sign : sign
            if !low.isEmpty { out += below(low) }
            if !high.isEmpty { out += above(high) }
            return out + " " + part(node, "e", depth)
        case "d":
            let facts = node.child("dPr"), open = facts?.child("begChr").map { $0.w() ?? "" } ?? "(", close = facts?.child("endChr").map { $0.w() ?? "" } ?? ")", between = facts?.child("sepChr").map { $0.w() ?? "" } ?? "|"
            let insides = node.children.filter { $0.name == "e" }
            if isLatex, insides.count == 1, let table = insides[0].children.first(where: { $0.name != "ctrlPr" }), insides[0].children.count(where: { $0.name != "ctrlPr" }) == 1 {
                // Brackets around a matrix are a matrix of their own in LaTeX.
                if table.name == "m", let kind = ["()": "pmatrix", "[]": "bmatrix", "||": "vmatrix", "{}": "Bmatrix"][open + close] { return matrix(table, kind, depth) }
                if table.name == "eqArr", open == "{", close.isEmpty { return lines(table, "cases", depth) }
            }
            let inside = insides.map { row($0.children, depth) }.joined(separator: isLatex && between == "|" ? " \\mid " : between)
            guard isLatex else { return open + inside + close }
            let isTall = ["\\frac", "\\sum", "\\int", "\\prod", "\\begin", "\\sqrt", "\\binom"].contains { inside.contains($0) }, isEven = !open.isEmpty && !close.isEmpty
            let (left, right) = (Self.fences[open] ?? open, Self.fences[close] ?? close)
            return isTall || !isEven ? "\\left\(left.isEmpty ? "." : left) \(inside) \\right\(right.isEmpty ? "." : right)" : left + (left.hasPrefix("\\") ? " " : "") + inside + right
        case "func":
            let name = part(node, "fName", depth), inside = part(node, "e", depth)
            return name + (node.child("e")?.children.first { $0.name != "ctrlPr" }?.name == "d" ? "" : " ") + inside
        case "limLow": return part(node, "e", depth) + below(part(node, "lim", depth))
        case "limUpp": return part(node, "e", depth) + above(part(node, "lim", depth))
        case "acc":
            let inside = part(node, "e", depth), sign = node.child("accPr", "chr")?.w() ?? "\u{302}"
            return isLatex ? "\\\(Self.accents[sign] ?? "hat"){\(inside)}" : inside + (sign.unicodeScalars.first.map { (0x300...0x36F).contains($0.value) || (0x20D0...0x20FF).contains($0.value) } == true ? sign : "")
        case "bar":
            let inside = part(node, "e", depth)
            return isLatex ? "\\\(node.child("barPr", "pos")?.w() == "top" ? "overline" : "underline"){\(inside)}" : inside
        case "m": return matrix(node, "matrix", depth)
        case "eqArr": return lines(node, "aligned", depth)
        case "e", "box", "borderBox", "groupChr", "phant", "ins", "moveTo", "oMath", "oMathPara", "sdt", "sdtContent", "smartTag", "hyperlink": return row(node.children, depth)
        default: return ""
        }
    }

    private func base(_ node: Node, _ depth: Int) -> String {
        let base = part(node, "e", depth)
        guard isLatex else { return base.count > 1 && base.contains(where: { " +-−·/".contains($0) }) ? Self.grouped(base) : base }
        return base.isEmpty ? "{}" : base.contains(where: { "^_".contains($0) }) ? "{\(base)}" : base
    }

    private func above(_ text: String) -> String {
        if isLatex { return text.count == 1 ? "^" + text : "^{\(text)}" }
        return Self.raised(text) ?? "^" + Self.grouped(text)
    }

    private func below(_ text: String) -> String {
        if isLatex { return text.count == 1 ? "_" + text : "_{\(text)}" }
        return Self.lowered(text) ?? "_" + Self.grouped(text)
    }

    private func matrix(_ node: Node, _ kind: String, _ depth: Int) -> String {
        let rows = node.children.filter { $0.name == "mr" }.map { $0.children.filter { $0.name == "e" }.map { row($0.children, depth) } }
        guard isLatex else { return "[" + rows.map { $0.joined(separator: ", ") }.joined(separator: "; ") + "]" }
        return "\\begin{\(kind)} " + rows.map { $0.joined(separator: " & ") }.joined(separator: " \\\\ ") + " \\end{\(kind)}"
    }

    private func lines(_ node: Node, _ kind: String, _ depth: Int) -> String {
        let lines = node.children.filter { $0.name == "e" }.map { row($0.children, depth) }
        return isLatex ? "\\begin{\(kind)} " + lines.joined(separator: " \\\\ ") + " \\end{\(kind)}" : lines.joined(separator: "; ")
    }

    private func run(_ node: Node) -> String {
        let facts = node.child("rPr"), text = node.children.filter { $0.name == "t" }.map(\.text).joined()
        guard isLatex else { return text.precomposedStringWithCompatibilityMapping }
        if facts?.child("nor")?.wIsOn == true { return text.trimmingCharacters(in: .whitespaces).isEmpty ? text : "\\text{\(text)}" }
        // Function names come as words standing up.
        let word = text.trimmingCharacters(in: .whitespaces)
        if MathParser.functions.contains(word) { return "\\" + word }
        var out = ""
        for scalar in text.unicodeScalars {
            // The slanted letters of Word's formula font are the ordinary ones, dressed.
            let plain = (0x1D400...0x1D7FF).contains(scalar.value) || scalar.value == 0x210E ? String(scalar).precomposedStringWithCompatibilityMapping : String(scalar)
            for character in plain { Self.join(&out, Self.commands[String(character)] ?? String(character)) }
        }
        return out
    }

    // MARK: Signs

    private static func grouped(_ text: String) -> String {
        text.count <= 1 || text.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "," } || text.hasPrefix("(") && text.hasSuffix(")") && text.dropFirst().dropLast().allSatisfy({ !"()".contains($0) }) ? text : "(\(text))"
    }

    private static let high: [Character: Character] = Dictionary(uniqueKeysWithValues: zip("0123456789+-−=()niabcdefghjklmoprstuvwxyz", "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁻⁼⁽⁾ⁿⁱᵃᵇᶜᵈᵉᶠᵍʰʲᵏˡᵐᵒᵖʳˢᵗᵘᵛʷˣʸᶻ"))
    private static let low: [Character: Character] = Dictionary(uniqueKeysWithValues: zip("0123456789+-−=()aehijklmnoprstuvx", "₀₁₂₃₄₅₆₇₈₉₊₋₋₌₍₎ₐₑₕᵢⱼₖₗₘₙₒₚᵣₛₜᵤᵥₓ"))
    private static func raised(_ text: String) -> String? { put(text, high) }
    private static func lowered(_ text: String) -> String? { put(text, low) }
    private static func put(_ text: String, _ signs: [Character: Character]) -> String? {
        let out = text.compactMap { signs[$0] }
        return out.count == text.count ? String(out) : nil
    }

    private static let fences = ["{": "\\{", "}": "\\}", "‖": "\\|", "⟨": "\\langle", "⟩": "\\rangle", "〈": "\\langle", "〉": "\\rangle", "⌊": "\\lfloor", "⌋": "\\rfloor", "⌈": "\\lceil", "⌉": "\\rceil"]
    private static let accents = ["\u{302}": "hat", "\u{303}": "tilde", "\u{304}": "bar", "\u{305}": "bar", "¯": "bar", "\u{307}": "dot", "\u{308}": "ddot", "\u{20D7}": "vec", "\u{20D1}": "vec", "→": "vec"]

    /// The command of each sign: what the app reads, the other way round, choosing the usual one
    /// where several say the same.
    private static let commands: [String: String] = {
        var out: [String: String] = [:]
        for known in [MathParser.greek, MathParser.symbols, MathParser.bigOperators] {
            for (name, sign) in known.sorted(by: { ($0.key.count, $0.key) < ($1.key.count, $1.key) }) where sign.unicodeScalars.allSatisfy({ $0.value > 126 }) && !sign.contains(where: \.isWhitespace) {
                if out[sign] == nil { out[sign] = "\\" + name }
            }
        }
        for (sign, name) in ["ε": "varepsilon", "ϵ": "epsilon", "φ": "varphi", "ϕ": "phi", "≤": "leq", "≥": "geq", "≠": "neq", "→": "to", "⇒": "Rightarrow", "⇔": "Leftrightarrow", "…": "ldots", "⋅": "cdot", "∙": "cdot", "√": "surd"] { out[sign] = "\\" + name }
        for sign in ["{", "}", "%", "$", "&", "#", "_"] { out[sign] = "\\" + sign }
        out["\\"] = "\\backslash"
        out["−"] = "-"
        out["′"] = "'"
        out["\u{200B}"] = ""
        out["\u{2061}"] = ""
        out["\u{A0}"] = " "
        return out
    }()
}
