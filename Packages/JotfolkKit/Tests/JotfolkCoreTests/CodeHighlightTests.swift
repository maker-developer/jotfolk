import Foundation
import Testing
@testable import JotfolkCore

struct CodeHighlightTests {
    /// The text of each token of `kind`, in order.
    private func words(_ code: String, _ language: CodeLanguage, _ kind: CodeTokenKind) -> [String] {
        let units = Array(code.utf16)
        return CodeHighlighter.tokens(in: code, language: language)
            .filter { $0.kind == kind }
            .map { String(decoding: units[$0.range], as: UTF16.self) }
    }

    @Test func swiftKeywordsStringsCommentsAndTypes() {
        let code = """
        // Greets someone
        func greet(_ name: String) -> String {
            let count = 3
            return "Hola, \\(name)" /* done */
        }
        """
        #expect(words(code, .swift, .keyword) == ["func", "let", "return"])
        #expect(words(code, .swift, .type) == ["String", "String"])
        #expect(words(code, .swift, .number) == ["3"])
        #expect(words(code, .swift, .string) == ["\"Hola, \\(name)\""])
        #expect(words(code, .swift, .comment) == ["// Greets someone", "/* done */"])
    }

    @Test func pythonCommentsAndTripleQuotes() {
        let code = "def area(r):\n    \"\"\"Circle\n    area\"\"\"\n    return 3.14 * r * r  # pi r²"
        #expect(words(code, .python, .keyword) == ["def", "return"])
        #expect(words(code, .python, .string) == ["\"\"\"Circle\n    area\"\"\""])
        #expect(words(code, .python, .number) == ["3.14"])
        #expect(words(code, .python, .comment) == ["# pi r²"])
    }

    @Test func sqlIgnoresCase() {
        let code = "SELECT name FROM users WHERE age > 18 -- adults"
        #expect(words(code, .sql, .keyword) == ["SELECT", "FROM", "WHERE"])
        #expect(words(code, .sql, .comment) == ["-- adults"])
    }

    @Test func jsonKeysReadAsAttributes() {
        let code = "{\"beta\": true, \"name\": \"Jot\", \"max\": 50}"
        #expect(words(code, .json, .attribute) == ["\"beta\"", "\"name\"", "\"max\""])
        #expect(words(code, .json, .string) == ["\"Jot\""])
        #expect(words(code, .json, .keyword) == ["true"])
        #expect(words(code, .json, .number) == ["50"])
    }

    @Test func htmlTagsAndAttributes() {
        let code = "<a href=\"/hola\">Hi</a><!-- end -->"
        #expect(words(code, .html, .tag) == ["<a", ">", "</a", ">"])
        #expect(words(code, .html, .attribute) == ["href"])
        #expect(words(code, .html, .string) == ["\"/hola\""])
        #expect(words(code, .html, .comment) == ["<!-- end -->"])
    }

    @Test func plainTextStaysPlain() {
        #expect(CodeHighlighter.tokens(in: "let x = 1", language: .plain).isEmpty)
    }

    @Test func rangesCountUTF16LikeTheTextViews() {
        // "é" and the emoji before the string shift it by their UTF-16 length.
        let code = "let é = \"👋 hi\""
        let token = CodeHighlighter.tokens(in: code, language: .swift).first { $0.kind == .string }
        #expect(token?.range == 8..<15)
    }

    @Test func unfinishedStringsAndCommentsStopAtTheEnd() {
        let tokens = CodeHighlighter.tokens(in: "x = \"open\n/* never closed", language: .javascript)
        #expect(tokens.map(\.kind) == [.string, .comment])
        #expect(tokens.last?.range.upperBound == ("x = \"open\n/* never closed" as NSString).length)
    }

    @Test func detectsCommonLanguages() {
        #expect(CodeLanguage.detect("import SwiftUI\n\nstruct A: View {}") == .swift)
        #expect(CodeLanguage.detect("def hello():\n    print('hi')") == .python)
        #expect(CodeLanguage.detect("const total = items.reduce((a, b) => a + b, 0)") == .javascript)
        #expect(CodeLanguage.detect("interface User { name: string }") == .typescript)
        #expect(CodeLanguage.detect("select * from users where id = 1") == .sql)
        #expect(CodeLanguage.detect("{\n  \"a\": 1\n}") == .json)
        #expect(CodeLanguage.detect("<div class=\"card\">Hola</div>") == .html)
        #expect(CodeLanguage.detect("$ npm install") == .shell)
        #expect(CodeLanguage.detect("package main\n\nfunc main() {}") == .go)
        #expect(CodeLanguage.detect("Gasto cardíaco = Frecuencia × Volumen") == .plain)
        #expect(CodeLanguage.detect("") == .plain)
        #expect(CodeLanguage.detect("Nota: repasar antes del examen") == .plain)
        #expect(CodeLanguage.detect("name: Jotfolk\nversion: 1") == .yaml)
    }

    @Test func readsFenceNames() {
        #expect(CodeLanguage(fence: "py") == .python)
        #expect(CodeLanguage(fence: " TypeScript ") == .typescript)
        #expect(CodeLanguage(fence: "c++") == .cpp)
        #expect(CodeLanguage(fence: "klingon") == nil)
        #expect(CodeLanguage.swift.fenceName == "swift")
        #expect(CodeLanguage.plain.fenceName == "")
    }

    @Test func markdownFencesKeepTheirLanguage() {
        let lines = MarkdownBlocks.lines("Intro\n```python\nprint(1)\n```\n```\nplain\n```")
        let code = lines.filter(\.isCode)
        #expect(code.map(\.language) == [.python, nil])
        #expect(code.first?.text == "print(1)")
    }
}
