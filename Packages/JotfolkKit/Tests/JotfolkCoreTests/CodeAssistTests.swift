import Testing
@testable import JotfolkCore

struct CodeAssistTests {
    private let table = SheetTable(columns: ["Nombre", "Importe", "Fecha"], rows: [
        [.text("Marta Ruiz"), .number(1234.5), .text("2026-12-01")], [.text("Luis"), .number(20), .text("2026-12-02")],
    ])

    @Test func onlyNamesAndKindsAreTold() {
        let sketch = CodeTableSketch(name: "Socios", table: table, isChosen: true)
        #expect(sketch.columns.map(\.kind) == ["text", "number", "date"])
        let asked = CodeAssist.ask("Hazme un gráfico", code: "", language: .javascript, tables: [sketch])
        #expect(asked.contains("\"Importe\" (number)"))
        for value in ["Marta", "Luis", "1234", "2026-12-01"] { #expect(!asked.contains(value)) }
    }

    @Test func errorsLoseWhatTheCellsHold() {
        let clean = CodeAssist.clean("ValueError: could not convert 'Marta Ruiz' (1234.5) in Importe", code: "float(x)", tables: [table])
        #expect(clean == "ValueError: could not convert '…' (…) in Importe")
        // What the person wrote in the code is already told.
        #expect(CodeAssist.clean("No sé qué es «Luis»", code: "Luis", tables: [table]) == "No sé qué es «Luis»")
    }

    @Test func theAnswerComesApart() {
        let answer = CodeAssist.read("Suma tus gastos.\n\n```python\nx = 1\n\nprint(x)\n```\n")
        #expect(answer == .init(words: "Suma tus gastos.", code: "x = 1\n\nprint(x)", language: .python))
        #expect(CodeAssist.read("No se puede.").code == nil)
        // Cut off: no half code.
        #expect(CodeAssist.read("Aquí va\n```js\nconst a = 1").code == nil)
        #expect(CodeAssist.read("````js\nconst a = `\n```\n`\n````").code == "const a = `\n```\n`")
    }

    @Test func itsToldTheRightFunctions() {
        let python = CodeAssist.system(language: .python, isOpen: false, spanish: true)
        #expect(python.contains("grafico(") && python.contains("DataFrame") && !python.contains("SQLite"))
        #expect(!CodeAssist.system(language: .sql, isOpen: false, spanish: true).contains("grafico("))
        #expect(CodeAssist.system(language: .javascript, isOpen: true, spanish: false).contains("chart("))
    }

    @Test func aPickedPartIsSaid() {
        let asked = CodeAssist.ask("Ponlo por semanas", code: "a\nb\nc\nd", language: .javascript, part: 2...3, tables: [])
        #expect(asked.contains("lines 2 to 3") && asked.contains("b\nc\n````"))
        #expect(CodeAssist.lines(3...9, of: "a\nb\nc") == "c")
        #expect(CodeAssist.lines(5...6, of: "a") == nil)
    }

    @Test func explanationsComeApart() {
        let read = CodeAssist.notes("Suma tus gastos.\n\n1 | Pide el límite.\n2-4 | Recorre las filas\ny las suma.\n40 | No existe.\nLíneas 6–9 | Lo dibuja.", lineCount: 7)
        #expect(read.summary == "Suma tus gastos.")
        #expect(read.notes == [.init(lines: 1...1, text: "Pide el límite."), .init(lines: 2...4, text: "Recorre las filas y las suma."), .init(lines: 6...7, text: "Lo dibuja.")])
        #expect(CodeAssist.notes("No es código.", lineCount: 1).notes.isEmpty)
    }
}
