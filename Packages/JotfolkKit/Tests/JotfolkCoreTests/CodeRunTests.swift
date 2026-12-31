import Foundation
import JavaScriptCore
import Testing
@testable import JotfolkCore

struct CodeRunTests {
    private struct Answer: Codable { var outputs: [CodeOutput]; var inputs: [CodeInput] }

    private func job(_ code: String, tables: [String: SheetTable] = [:], source: String? = nil, inputs: [String: RunValue] = [:], spanish: Bool = true) -> CodeJob {
        CodeJob(code: code, tables: tables, names: Array(tables.keys), source: source, inputs: inputs, spanish: spanish, today: "2026-12-21")
    }

    private func run(_ job: CodeJob) throws -> Answer {
        let context = try #require(JSContext())
        var answer: String?
        let done: @convention(block) (String) -> Void = { answer = $0 }
        context.setObject(done, forKeyedSubscript: "finished" as NSString)
        context.evaluateScript(CodePrelude.script)
        #expect(context.exception == nil, "\(String(describing: context.exception))")
        context.setObject(String(decoding: try JSONEncoder().encode(job), as: UTF8.self), forKeyedSubscript: "job" as NSString)
        context.evaluateScript("__run(job, finished)")
        return try JSONDecoder().decode(Answer.self, from: Data(try #require(answer).utf8))
    }

    private let spent = SheetTable(columns: ["Fecha", "Tipo", "Precio"], rows: [
        [.text("2026-08-02"), .text("Comida"), .number(10)], [.text("2026-09-02"), .text("Ocio"), .number(20)],
        [.text("2026-10-05"), .text("comida "), .number(30)], [.text("2026-11-05"), .text("Comida"), .number(40)],
        [.text("2026-12-05"), .text("Ocio"), .number(5)],
    ])

    @Test func showsTheLastValueAndWhatItLogs() throws {
        #expect(try run(job("2 + 3")).outputs.first?.text == "5")
        #expect(try run(job("console.log('a', 1); 7")).outputs.map(\.text) == ["a 1"])
        #expect(try run(job("Promise.resolve(4)")).outputs.first?.text == "4")
    }

    @Test func errorsSayWhere() throws {
        let thrown = try run(job("const a = 1\n\nnada(a)")).outputs.last
        #expect(thrown?.kind == .error)
        #expect(thrown?.line == 3)
        #expect(thrown?.text?.contains("nada") == true)
        let broken = try run(job("let a = 1\nlet b = = 2")).outputs.last
        #expect(broken?.kind == .error && broken?.line == nil, "\(String(describing: broken))")
        let missing = try run(job("datos('Otra')", tables: ["Gastos": spent])).outputs.last
        #expect(missing?.text?.contains("Gastos") == true)
        #expect(missing?.line == nil)
    }

    @Test func nothingReachesTheNetwork() throws {
        #expect(try run(job("[typeof fetch, typeof XMLHttpRequest, typeof WebSocket, typeof importScripts].join()")).outputs.first?.text == "undefined,undefined,undefined,undefined")
    }

    @Test func inputsKeepWhatWasChosen() throws {
        let code = "const n = entrada('Años', 5, {min: 1, max: 9}); mostrar(n)"
        #expect(try run(job(code)).outputs.first?.text == "5")
        let changed = try run(job(code, inputs: ["Años": .number(40)]))
        #expect(changed.outputs.first?.text == "9")
        #expect(changed.inputs.first?.max == 9)
        // An answer of another kind is left aside.
        #expect(try run(job(code, inputs: ["Años": .text("x")])).outputs.first?.text == "5")
    }

    @Test func recipesAddUpRight() throws {
        let groups = try run(job(CodeRecipe.groups.code(spanish: true), tables: ["Gastos": spent], source: "Gastos"))
        #expect(groups.inputs.map(\.value) == [.text("Tipo"), .text("Precio")])
        #expect(groups.outputs.first?.value == .number(105))
        #expect(groups.outputs.last?.rows?.first == [.text("Comida"), .number(50)])

        let months = try run(job(CodeRecipe.months.code(spanish: true), tables: ["G": spent], source: "G"))
        #expect(months.outputs.first { $0.kind == .chart }?.labels == ["ago 26", "sep 26", "oct 26", "nov 26", "dic 26"])

        // December isn't over, so the line is 10, 20, 30, 40: next comes 50.
        let forecast = try run(job(CodeRecipe.forecast.code(spanish: true), tables: ["G": spent], source: "G"))
        #expect(forecast.outputs.first?.value == .number(50))

        let top = try run(job(CodeRecipe.top.code(spanish: true), tables: ["G": spent], source: "G", inputs: ["Cuántas": .number(1)]))
        #expect(top.outputs.first?.rows?.first?.last == .number(40))

        let repeated = SheetTable(columns: ["Nombre"], rows: [[.text("José  Pérez")], [.text("jose perez")], [.text("Ana")]])
        let copies = try run(job(CodeRecipe.duplicates.code(spanish: true), tables: ["C": repeated], source: "C"))
        #expect(copies.outputs[1].value == .number(1))
    }

    @Test func calculatorsAreRight() throws {
        let loan = try run(job(CodeRecipe.loan.code(spanish: false), spanish: false))
        #expect(abs((loan.outputs[0].value?.number ?? 0) - 711.32) < 0.01)
        let grade = try run(job(CodeRecipe.grade.code(spanish: true)))
        #expect(abs((grade.outputs[0].value?.number ?? 0) - 8.5) < 1e-9)
        let split = try run(job(CodeRecipe.split.code(spanish: true), inputs: ["Ana ha pagado": .number(90)]))
        #expect(split.outputs.last?.rows?.count == 2)
        #expect(split.outputs.last?.rows?.first == [.text("Luis"), .text("Ana"), .number(30)])
        let savings = try run(job(CodeRecipe.savings.code(spanish: true), inputs: ["Rendimiento anual %": .number(0)]))
        #expect(savings.outputs[0].value == .number(19000))
    }

    @Test(arguments: CodeRecipe.allCases, [true, false])
    func everyRecipeRuns(_ recipe: CodeRecipe, _ spanish: Bool) throws {
        let code = recipe.code(spanish: spanish)
        #expect(!code.contains("{{") && !code.contains("}}"))
        let example = CodeTables.example(spanish: spanish)
        let answer = try run(job(code, tables: recipe.usesData ? ["E": example] : [:], source: "E", spanish: spanish))
        #expect(answer.outputs.allSatisfy { $0.kind != .error }, "\(answer.outputs.last?.text ?? "")")
        #expect(!answer.outputs.isEmpty)
        #expect(CodeTables.readsChosen(code, language: .javascript) == recipe.usesData)
        #expect(CodeLanguage.javascript.runs)
    }

    @Test func sqlReadsTables() {
        let result = CodeSQL.run(job("SELECT Tipo, SUM(Precio) AS Total FROM \"Mis gastos\" GROUP BY lower(trim(Tipo)) ORDER BY Total DESC; SELECT count(*) FROM datos", tables: ["Mis gastos": spent], source: "Mis gastos"))
        #expect(result.outputs.count == 2)
        #expect(result.outputs[0].rows?.first?.last == .number(80))
        #expect(result.outputs[1].rows == [[.number(5)]])
    }

    @Test func sqlStaysInside() {
        #expect(CodeSQL.run(job("SELECT 1;\nSELECT x FROM nada")).outputs.last?.line == 2)
        #expect(CodeSQL.run(job("ATTACH '/tmp/x.db' AS x")).failed)
        let endless = CodeSQL.run(job("WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n) SELECT max(x) FROM n"), seconds: 0.2)
        #expect(endless.outputs.last?.text == CodeSQL.tooLong(job("")))
    }

    @Test func sheetsBecomeTables() throws {
        var sheet = Sheet(name: "Hoja 1")
        let cells = [["Mis gastos"], [], ["Fecha", "Qué", "Precio", "", "Otra"], ["2026-12-20", "Pan", "2"], ["2026-12-21", "Cena", "=C4*10"], ["Total", "", "=SUM(C4:C5)"], [], ["Suelto"]]
        for (row, values) in cells.enumerated() { for (column, input) in values.enumerated() where !input.isEmpty { sheet[CellAddress(column: column, row: row)] = SheetCell(input: input) } }
        let table = try #require(CodeTables.table(in: Workbook(sheets: [sheet]), sheet: 0))
        #expect(table.columns == ["Fecha", "Qué", "Precio"])
        #expect(table.rows == [[.text("2026-12-20"), .text("Pan"), .number(2)], [.text("2026-12-21"), .text("Cena"), .number(20)]])
    }

    @Test func functionsStartOverDataThatSuitsThem() {
        let words = SheetTable(columns: ["Nombre", "Estado"], rows: [[.text("Ana"), .text("Hecho")]])
        let sums = SheetTable(columns: ["Qué", "Precio"], rows: [[.text("Pan"), .number(2)], [.text("Té"), .empty]])
        #expect(!CodeRecipe.groups.fits(words) && CodeRecipe.duplicates.fits(words))
        #expect(CodeRecipe.groups.fits(sums) && !CodeRecipe.months.fits(sums))
        #expect(CodeRecipe.allCases.filter(\.usesData).allSatisfy { $0.fits(CodeTables.example(spanish: true)) })
    }

    @Test func onlyNamedDataIsHandedOver() {
        #expect(CodeTables.mentioned(in: "datos('GASTOS de casa')", of: ["Gastos de casa", "Contraseñas"]) == ["Gastos de casa"])
    }

    @Test func resultsAreKeptWhole() throws {
        var state = CodeRunState(recipe: "loan", source: "G")
        state.inputs = ["a": .number(1.5), "b": .bool(true), "c": .text("x")]
        state.result = CodeResult(outputs: [CodeOutput(kind: .table, columns: ["A"], rows: [[.null], [.number(2)]])], at: Date(timeIntervalSince1970: 5))
        #expect(try JSONDecoder().decode(CodeRunState.self, from: JSONEncoder().encode(state)) == state)
        #expect(state.result?.outputs[0].sheet(named: "S")?[CellAddress(column: 0, row: 2)].input == "2")
    }

    @Test func pythonRunsAndReadsItsData() {
        #expect(CodeLanguage.python.runs)
        #expect(CodeTables.readsChosen("gastos = df()", language: .python))
        #expect(CodeTables.readsChosen("for r in datos():", language: .python))
        #expect(!CodeTables.readsChosen("print(1)", language: .python))
        let functions = CodeFunction.all(for: .python)
        #expect(functions.contains { $0.name == "df" })
        #expect(!CodeFunction.all(for: .javascript).contains { $0.name == "df" })
        // A dict's keys are in quotes.
        #expect(functions.first { $0.name == "chart" }?.example(spanish: true).contains("{\"A\": 3") == true)
        let named = CodeSuggestions.at(4, in: "df(\"", language: .python, order: ["Gastos"], spanish: true, all: true)
        #expect(named?.items.first?.label == "Gastos")
    }
}
