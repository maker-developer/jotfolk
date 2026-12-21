import Foundation
import Testing
@testable import JotfolkCore

/// `|` is the caret; two of them, a selection.
@Suite struct CodeEditingTests {
    private func read(_ marked: String) -> (String, Range<Int>) {
        let parts = marked.components(separatedBy: "|")
        let start = parts[0].utf16.count
        return (parts.joined(), start..<(parts.count > 2 ? start + parts[1].utf16.count : start))
    }

    private func mark(_ edit: CodeEdit?, _ code: String) -> String? {
        guard let edit else { return nil }
        let text = NSMutableString(string: edit.applied(to: code))
        if !edit.selection.isEmpty { text.insert("|", at: edit.selection.upperBound) }
        text.insert("|", at: edit.selection.lowerBound)
        return text as String
    }

    private func type(_ key: String, _ marked: String, _ language: CodeLanguage = .javascript) -> String? {
        let (code, selection) = read(marked)
        return mark(CodeTyping.typed(key, in: code, selection: selection, language: language), code)
    }

    @Test func signsCloseThemselves() {
        #expect(type("(", "suma|") == "suma(|)")
        #expect(type("(", "|suma") == nil)
        #expect(type("\"", "f(|)") == "f(\"|\")")
        #expect(type("'", "don|") == nil)
        #expect(type("'", "|", .swift) == nil)
        #expect(type("(", "\"a|\"") == nil)
        #expect(type("{", "// a|") == nil)
        #expect(type(")", "f(|)") == "f()|")
        #expect(type("\"", "\"a|\"") == "\"a\"|")
        #expect(type("(", "a |b| c") == "a (|b|) c")
        #expect(type("\"", "|b|") == "\"|b|\"")
    }

    @Test func returnKeepsItsPlace() {
        #expect(type("\n", "if (a) {|}") == "if (a) {\n  |\n}")
        #expect(type("\n", "  a|") == "  a\n  |")
        #expect(type("\n", "def f():|", .python) == "def f():\n    |")
        #expect(type("\n", "\tif x {|", .swift) == "\tif x {\n\t\t|")
        #expect(type("}", "if a {\n    |", .swift) == "if a {\n}|")
    }

    @Test func backspaceTakesPairsAndSteps() {
        func back(_ marked: String) -> String? { let (code, selection) = read(marked); return mark(CodeTyping.backspace(in: code, selection: selection, language: .javascript), code) }
        #expect(back("f(|)") == "f|")
        #expect(back("\"|\"") == "|")
        #expect(back("  b\n    |a") == "  b\n  |a")
        #expect(back("ab|") == nil)
    }

    @Test func linesMoveAndIndent() {
        let (code, selection) = read("a\n|b\nc|\nd")
        #expect(mark(CodeTyping.indent(in: code, selection: selection, language: .javascript), code) == "a\n|  b\n  c|\nd")
        #expect(mark(CodeTyping.move(in: code, selection: selection, down: true), code) == "a\nd\n|b\nc|")
        #expect(mark(CodeTyping.move(in: code, selection: selection, down: false), code) == "|b\nc|\na\nd")
        #expect(CodeTyping.move(in: "a", selection: 0..<0, down: true) == nil)
        #expect(mark(CodeTyping.duplicate(in: "ab", selection: 1..<1), "ab") == "ab\na|b")
        #expect(CodeTyping.deleteLines(in: "a\nb", selection: 2..<2).applied(to: "a\nb") == "a")
        #expect(mark(CodeTyping.outdent(in: "    a", selection: 5..<5, language: .swift), "    a") == "a|")
        #expect(CodeTyping.indent(in: "a", selection: 1..<1, language: .javascript).text == " ")
        #expect(CodeTyping.move(in: "a\n", selection: 0..<0, down: true)?.applied(to: "a\n") == "\na")
    }

    @Test func commentsComeAndGo() throws {
        for (language, code) in [(CodeLanguage.javascript, "  a\n\n    b"), (.html, "<p>a</p>"), (.python, "x = 1"), (.sql, "SELECT 1"), (.css, "a { }")] {
            let all = 0..<code.utf16.count
            let once = try #require(CodeTyping.toggleComment(in: code, selection: all, language: language)).applied(to: code)
            #expect(once != code)
            #expect(CodeTyping.toggleComment(in: once, selection: 0..<once.utf16.count, language: language)?.applied(to: once) == code)
        }
        #expect(CodeTyping.toggleComment(in: "{}", selection: 0..<0, language: .json) == nil)
    }

    @Test func bracketsFindTheirPair() throws {
        let pair = try #require(CodeTyping.bracketPair(at: 1, in: "(a \")\" [b])", language: .javascript))
        #expect(pair == (0, 10))
        #expect(CodeTyping.bracketPair(at: 1, in: "(]", language: .javascript) == nil)
    }

    @Test func piecesFold() {
        let code = "function a() {\n  if (b) {\n    c()\n  }\n}\nd([1,\n2])"
        let folds = CodeFold.all(in: code, language: .javascript)
        // What's between the first line and the closing one; a pair of lines has nothing to hide.
        #expect(folds == [CodeFold(line: 0, last: 3), CodeFold(line: 1, last: 2)])
        #expect(CodeFold.all(in: "def a():\n  b\n\n  c\nd", language: .python) == [CodeFold(line: 0, last: 3)])
    }

    @Test func suggestionsKnowTheData() throws {
        let data = ["Gastos": ["Tipo", "Importe total"], "Otra": ["Nada"]]
        func at(_ marked: String, _ language: CodeLanguage = .javascript, chosen: [String] = []) -> (CodeSuggestions?, String) {
            let (code, caret) = read(marked)
            return (CodeSuggestions.at(caret.lowerBound, in: code, language: language, data: data, order: ["Gastos", "Otra"], chosen: chosen, spanish: true), code)
        }
        #expect(at("datos(\"|\")").0?.items.map(\.label) == ["Gastos", "Otra"])
        #expect(at("const g = datos(\"Gastos\")\nsuma(g, \"|\")").0?.items.map(\.label) == ["Tipo", "Importe total"])
        #expect(at("grafico(\"b|\")").0?.items.map(\.label) == ["barras"])
        #expect(at("const sueldo = 1\nsue|").0?.items.map(\.label) == ["sueldo"])
        #expect(at("// da|").0 == nil)
        #expect(at("12|").0 == nil)
        let (found, code) = at("cif|")
        let item = try #require(found?.items.first)
        #expect(mark(found?.edit(item, in: code), code) == "cifra(\"|\")")
        #expect(at("SELECT im|", .sql, chosen: ["Importe total"]).0?.items.first?.insert == "\"Importe total\"")
        #expect(at("SEL|", .sql).0?.items.first?.label == "SELECT")
        #expect(at("fil.fi|", chosen: ["Fin"]).0?.items.map(\.label) == ["Fin", "filter", "find", "fil"])
    }

    @Test func functionsExistInTheRunner() {
        for function in CodeFunction.all {
            #expect(CodePrelude.script.contains("\(function.name): "))
            #expect(CodePrelude.script.contains("\(function.nombre): "))
        }
    }
}
