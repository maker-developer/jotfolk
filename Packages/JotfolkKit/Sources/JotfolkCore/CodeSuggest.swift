import Foundation

/// One thing the editor offers to finish what's being written.
public struct CodeSuggestion: Equatable, Sendable, Identifiable {
    public enum Kind: Sendable { case function, word, name, data, column }
    /// What it's called.
    public var label: String
    /// What's written; the caret ends `back` characters before its end.
    public var insert: String
    public var back = 0
    /// What it's for, in a few words.
    public var detail: String?
    public var kind: Kind
    public var id: String { "\(kind)|\(label)" }
}

public struct CodeSuggestions: Equatable, Sendable {
    /// What they take the place of.
    public var range: Range<Int>
    public var items: [CodeSuggestion]

    /// What fits at the caret: the person's data by name inside quotes, their columns, Jotfolk's
    /// functions, the language's words and the names already in the text. `data` has the columns
    /// of each source, `chosen` those of the block's own. `isNote` is code that runs in a note.
    public static func at(_ caret: Int, in code: String, language: CodeLanguage, data: [String: [String]] = [:], order: [String] = [], chosen: [String] = [], isNote: Bool = true, spanish: Bool, all: Bool = false) -> CodeSuggestions? {
        let text = code as NSString
        guard caret <= text.length, language != .plain else { return nil }
        // In the middle of a word there's nothing to finish.
        guard !CodeTyping.isWord(CodeTyping.character(text, caret)) else { return nil }
        let place = CodeTyping.place(at: caret, in: code, language: language)
        guard place != .comment else { return nil }
        let runs = isNote && language.runs
        var start = caret
        if place == .string {
            while start > 0, let before = CodeTyping.character(text, start - 1), !["\"", "'", "`", "\n"].contains(before) { start -= 1 }
            guard runs, start > 0 else { return nil }
            let written = text.substring(with: NSRange(location: start, length: caret - start))
            let line = text.lineRange(for: NSRange(location: start, length: 0)).location
            let before = text.substring(with: NSRange(location: line, length: start - 1 - line))
            var items: [CodeSuggestion]
            if language != .sql, before.range(of: #"\b(data|datos|df)\s*\(\s*$"#, options: .regularExpression) != nil {
                items = order.map { CodeSuggestion(label: $0, insert: $0, kind: .data) }
            } else if language != .sql, before.range(of: #"\b(chart|grafico|gráfico)\s*\(\s*$"#, options: .regularExpression) != nil {
                items = (spanish ? ["barras", "linea", "area", "rosquilla"] : ["bars", "line", "area", "donut"]).map { CodeSuggestion(label: $0, insert: $0, kind: .word) }
            } else if language == .sql {
                items = order.map { CodeSuggestion(label: $0, insert: $0, kind: .data) } + columns(in: code, data: data, chosen: chosen).map { CodeSuggestion(label: $0, insert: $0, kind: .column) }
            } else {
                items = columns(in: code, data: data, chosen: chosen).map { CodeSuggestion(label: $0, insert: $0, kind: .column) }
            }
            items = ranked(items, by: written)
            return items.isEmpty ? nil : CodeSuggestions(range: start..<caret, items: items)
        }
        while start > 0, CodeTyping.isWord(CodeTyping.character(text, start - 1)) { start -= 1 }
        let written = text.substring(with: NSRange(location: start, length: caret - start))
        if let first = written.unicodeScalars.first, CharacterSet.decimalDigits.contains(first) { return nil }
        let isMember = CodeTyping.character(text, start - 1) == "."
        guard !written.isEmpty || all || (isMember && runs) else { return nil }

        var items: [CodeSuggestion] = []
        if isMember {
            if runs {
                items += columns(in: code, data: data, chosen: chosen).filter(isPlainName).map { CodeSuggestion(label: $0, insert: $0, kind: .column) }
                if language == .javascript || language == .python { items += (language == .python ? pythonMembers : members).map { CodeSuggestion(label: $0.0, insert: $0.0 + $0.1, back: $0.1.isEmpty ? 0 : 1, kind: .function) } }
            }
        } else {
            if runs, language != .sql { items += CodeFunction.all(for: language).map { $0.suggestion(spanish: spanish) } }
            if runs, language == .sql {
                items += [CodeSuggestion(label: spanish ? "datos" : "data", insert: spanish ? "datos" : "data", detail: spanish ? "Los datos elegidos" : "The chosen data", kind: .data)]
                items += order.map { CodeSuggestion(label: $0, insert: isPlainName($0) ? $0 : "\"\($0)\"", kind: .data) }
                items += columns(in: code, data: data, chosen: chosen).map { CodeSuggestion(label: $0, insert: isPlainName($0) ? $0 : "\"\($0)\"", kind: .column) }
            }
            let upper = language == .sql && written == written.uppercased()
            items += CodeHighlighter.Rules.for(language).keywords.filter { $0.count > 2 && isPlainName($0) }.sorted().map { word in
                CodeSuggestion(label: upper ? word.uppercased() : word, insert: upper ? word.uppercased() : word, kind: .word)
            }
        }
        items += names(in: code, except: start..<caret, language: language).map { CodeSuggestion(label: $0, insert: $0, kind: .name) }
        var seen: Set<String> = []
        items = ranked(items, by: written).filter { seen.insert($0.label).inserted }
        // The word is whole already.
        if items.count == 1, items[0].label == written, items[0].insert == written { return nil }
        return items.isEmpty ? nil : CodeSuggestions(range: start..<caret, items: items)
    }

    /// What a suggestion writes. A call already followed by its bracket keeps it.
    public func edit(_ item: CodeSuggestion, in code: String) -> CodeEdit {
        let after = CodeTyping.character(code as NSString, range.upperBound)
        var insert = item.insert, back = item.back
        if after == "(", let open = insert.firstIndex(of: "(") { insert = String(insert[..<open]); back = 0 }
        let caret = range.lowerBound + insert.utf16.count - back
        return CodeEdit(range: range, text: insert, selection: caret..<caret)
    }

    /// The columns of the data the code names, or of the chosen one.
    private static func columns(in code: String, data: [String: [String]], chosen: [String]) -> [String] {
        var seen: Set<String> = []
        return (chosen + CodeTables.mentioned(in: code, of: data.keys.filter { $0.count > 1 }.sorted()).flatMap { data[$0] ?? [] }).filter { seen.insert($0).inserted }
    }

    /// Those that start as it's written, then those with it inside; accents don't matter.
    private static func ranked(_ items: [CodeSuggestion], by written: String) -> [CodeSuggestion] {
        guard !written.isEmpty else { return Array(items.prefix(40)) }
        let key = CodeTables.fold(written)
        var first: [CodeSuggestion] = [], rest: [CodeSuggestion] = []
        for item in items {
            let label = CodeTables.fold(item.label)
            if label.hasPrefix(key) { first.append(item) } else if key.count > 1, label.contains(key) { rest.append(item) }
        }
        return Array((first + rest).prefix(24))
    }

    private static func isPlainName(_ name: String) -> Bool {
        name.wholeMatch(of: /[\p{L}_$][\p{L}\p{N}_$]*/) != nil
    }

    /// The names written in the code, the nearest to the caret first.
    private static func names(in code: String, except own: Range<Int>, language: CodeLanguage) -> [String] {
        let units = Array(code.utf16)
        var skip = CodeHighlighter.tokens(in: code, language: language, limit: .max).filter { $0.kind != .type }.map(\.range)[...]
        var found: [String: Int] = [:]
        var i = 0
        func isPart(_ u: UInt16) -> Bool { (u >= 48 && u <= 57) || (u >= 65 && u <= 90) || (u >= 97 && u <= 122) || u == 95 || u == 36 || u > 191 }
        while i < units.count {
            while let next = skip.first, next.upperBound <= i { skip.removeFirst() }
            if let next = skip.first, next.contains(i) { i = next.upperBound; continue }
            guard isPart(units[i]) else { i += 1; continue }
            var end = i + 1
            while end < units.count, isPart(units[end]) { end += 1 }
            if end - i > 2, !(units[i] >= 48 && units[i] <= 57), i != own.lowerBound {
                let name = String(decoding: units[i..<end], as: UTF16.self)
                found[name] = min(found[name] ?? .max, abs(i - own.lowerBound))
            }
            i = end
        }
        return found.sorted { $0.value < $1.value }.map(\.key)
    }

    private static let pythonMembers: [(String, String)] = [("append", "()"), ("items", "()"), ("keys", "()"), ("values", "()"), ("get", "()"), ("split", "()"), ("join", "()"), ("strip", "()"), ("replace", "()"), ("lower", "()"), ("upper", "()"), ("format", "()"), ("groupby", "()"), ("sum", "()"), ("mean", "()"), ("sort_values", "()"), ("head", "()"), ("describe", "()"), ("merge", "()"), ("dt", ""), ("loc", "")]
    private static let members: [(String, String)] = [("map", "()"), ("filter", "()"), ("sort", "()"), ("slice", "()"), ("find", "()"), ("forEach", "()"), ("reduce", "()"), ("join", "()"), ("push", "()"), ("includes", "()"), ("length", ""), ("toUpperCase", "()"), ("toLowerCase", "()"), ("split", "()")]
}

/// What a note's JavaScript can call, for the suggestions and the guide.
public struct CodeFunction: Sendable, Identifiable {
    public var name: String
    public var nombre: String
    /// How it's called, `{{English|Español}}`.
    var form: String
    var purpose: (String, String)
    public var id: String { name }

    public func title(spanish: Bool) -> String { spanish ? nombre : name }
    public func purpose(spanish: Bool) -> String { spanish ? purpose.1 : purpose.0 }
    /// A line to try it with.
    public func example(spanish: Bool) -> String { title(spanish: spanish) + CodeRecipe.written(form, spanish: spanish) }

    func suggestion(spanish: Bool) -> CodeSuggestion {
        let name = title(spanish: spanish)
        // The first thing it asks for is where the caret waits, in quotes when it's a name.
        let quoted = form.hasPrefix("(\"")
        return CodeSuggestion(label: name, insert: name + (quoted ? "(\"\")" : "()"), back: quoted ? 2 : 1, detail: purpose(spanish: spanish), kind: .function)
    }

    /// Those of a language: Python has pandas' tables too, and writes its own way.
    public static func all(for language: CodeLanguage) -> [CodeFunction] {
        guard language == .python else { return all }
        var list = all
        list.insert(.init(name: "df", nombre: "df", form: "()", purpose: ("Your data as a pandas table", "Tus datos como tabla de pandas")), at: 1)
        if let chart = list.firstIndex(where: { $0.name == "chart" }) { list[chart].form = "(\"{{bars|barras}}\", {\"A\": 3, \"B\": 5})" }
        return list
    }

    public static let all: [CodeFunction] = [
        .init(name: "data", nombre: "datos", form: "()", purpose: ("The rows of your data", "Las filas de tus datos")),
        .init(name: "input", nombre: "entrada", form: "(\"{{Price|Precio}}\", 100)", purpose: ("Asks for a value", "Pide un valor")),
        .init(name: "choice", nombre: "opcion", form: "(\"{{Size|Talla}}\", [\"S\", \"M\", \"L\"])", purpose: ("Lets you choose one", "Deja elegir una")),
        .init(name: "column", nombre: "columna", form: "(\"{{Column|Columna}}\", \"{{number|numero}}\")", purpose: ("Lets you choose a column", "Deja elegir una columna")),
        .init(name: "show", nombre: "mostrar", form: "({{\"Hello\"|\"Hola\"}})", purpose: ("Shows something", "Muestra algo")),
        .init(name: "metric", nombre: "cifra", form: "(\"Total\", 42)", purpose: ("Shows a big figure", "Muestra una cifra grande")),
        .init(name: "table", nombre: "tabla", form: "(data())", purpose: ("Shows rows as a table", "Muestra filas en una tabla")),
        .init(name: "chart", nombre: "grafico", form: "(\"{{bars|barras}}\", { A: 3, B: 5 })", purpose: ("Draws a chart", "Dibuja un gráfico")),
        .init(name: "sum", nombre: "suma", form: "([1, 2, 3])", purpose: ("Adds up", "Suma")),
        .init(name: "average", nombre: "media", form: "([1, 2, 3])", purpose: ("The average", "La media")),
        .init(name: "median", nombre: "mediana", form: "([1, 2, 9])", purpose: ("The middle value", "El valor central")),
        .init(name: "group", nombre: "agrupar", form: "(data(), \"{{Kind|Tipo}}\")", purpose: ("Gathers rows by a column", "Junta filas por una columna")),
        .init(name: "round", nombre: "redondear", form: "(3.14159, 2)", purpose: ("Rounds a number", "Redondea un número")),
        .init(name: "month", nombre: "mes", form: "(\"2026-12-21\")", purpose: ("The month of a date", "El mes de una fecha")),
    ]
}
