import Foundation
import Testing
@testable import JotfolkCore

struct SpreadsheetTests {
    private func book(_ cells: [String: String], name: String = "Hoja 1", more: [Sheet] = []) -> Workbook {
        Workbook(sheets: [Sheet(name: name, cells: cells.mapValues { SheetCell(input: $0) })] + more)
    }

    private func value(_ workbook: Workbook, _ address: String, sheet: Int = 0) -> SheetValue {
        SheetCalculator(workbook).value(sheet: sheet, CellAddress(address)!)
    }

    /// Late in the evening it's already tomorrow somewhere else: the day is the one where they are.
    @Test func todayIsTheDayWhereTheyAre() throws {
        for hour in [0, 23] {
            let moment = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: hour, minute: 30)))
            #expect(SheetCalculator(book(["A1": "=TODAY()"]), today: moment).value(sheet: 0, CellAddress("A1")!) == .text("2026-12-25"))
        }
    }

    @Test func aTotalThatStopsShortIsSeen() {
        let gaps = SheetGap.find(in: book(["A2": "Luz", "B2": "40", "A3": "Agua", "B3": "25", "A4": "Internet", "B4": "30", "B5": "=SUM($B$2:$B$3)"]))
        #expect(gaps.count == 1)
        #expect(gaps.first?.missed == CellAddress("B4") && gaps.first?.total == CellAddress("B5") && gaps.first?.label == "Internet")
        // Along a row too.
        #expect(SheetGap.find(in: book(["A1": "Enero", "B1": "Febrero", "C1": "Marzo", "A2": "1", "B2": "2", "C2": "3", "D2": "=SUM(A2:B2)"])).first?.label == "Marzo")
    }

    @Test func aTotalThatIsRightIsLeftAlone() {
        func none(_ cells: [String: String]) -> Bool { SheetGap.find(in: book(cells)).isEmpty }
        #expect(none(["B2": "40", "B3": "25", "B4": "=SUM(B2:B3)"]))
        // What's before the range, like the money there is, isn't part of what's spent.
        #expect(none(["B1": "6000", "B2": "40", "B3": "25", "B4": "=SUM(B2:B3)", "B5": "=B1-B4"]))
        // Counted some other way, or a total itself.
        #expect(none(["B2": "40", "B3": "25", "B4": "10", "B5": "=SUM(B2:B3)-B4"]))
        #expect(none(["B2": "40", "B3": "25", "B4": "=SUM(B2:B3)", "B5": "=SUM(B2:B3)*2"]))
        // Words, a gap, or a part added up elsewhere.
        #expect(none(["B2": "40", "B3": "25", "B4": "nota", "B5": "=SUM(B2:B3)"]))
        #expect(none(["B2": "40", "B3": "25", "B5": "8", "B6": "=SUM(B2:B3)"]))
        #expect(none(["B2": "40", "B3": "25", "B4": "30", "D9": "=SUM(B2:B3)"]))
    }

    @Test func addressesReadAndWrite() {
        #expect(CellAddress("A1") == CellAddress(column: 0, row: 0))
        #expect(CellAddress("$B$12") == CellAddress(column: 1, row: 11))
        #expect(CellAddress("aa3")?.column == 26)
        #expect(CellAddress("A0") == nil)
        #expect(CellAddress("1A") == nil)
        #expect(CellAddress.columnName(0) == "A")
        #expect(CellAddress.columnName(25) == "Z")
        #expect(CellAddress.columnName(27) == "AB")
    }

    @Test func numbersAsPeopleTypeThem() {
        #expect(SheetNumber.parse("1,234.5")?.value == 1234.5)
        #expect(SheetNumber.parse("$12")?.format == .currency)
        #expect(SheetNumber.parse("15%")?.value == 0.15)
        #expect(SheetNumber.parse("Comida") == nil)
        #expect(SheetNumber.plain(3) == "3")
        #expect(SheetNumber.plain(0.25) == "0.25")
        #expect(SheetNumber.plain(1 / 3) == "0.3333333333")
    }

    @Test func formulasWorkOut() {
        let workbook = book([
            "A1": "10", "A2": "20", "A3": "$30", "A4": "Comida",
            "B1": "=A1+A2*2", "B2": "=SUM(A1:A4)", "B3": "=SUMA(A1:A3)/3", "B4": "=PROMEDIO(A1:A3)",
            "B5": "=SI(A1>5;\"alto\";\"bajo\")", "B6": "=A4&\" y más\"", "B7": "=(1+2)^2", "B8": "=-A1+50%",
            "B9": "=MAX(A1:A3)-MIN(A1:A3)", "B10": "=CONTAR(A1:A4)", "B11": "=CONTARA(A1:A4)",
            "B12": "=ROUND(2/3, 2)", "B13": "=A1/0", "B14": "=SI.ERROR(A1/0; 0)", "B15": "=NOPE(1)",
            "B16": "=UPPER(A4)", "B17": "=A1 = 10",
        ])
        #expect(value(workbook, "B1") == .number(50))
        #expect(value(workbook, "B2") == .number(60))
        #expect(value(workbook, "B3") == .number(20))
        #expect(value(workbook, "B4") == .number(20))
        #expect(value(workbook, "B5") == .text("alto"))
        #expect(value(workbook, "B6") == .text("Comida y más"))
        #expect(value(workbook, "B7") == .number(9))
        #expect(value(workbook, "B8") == .number(-9.5))
        #expect(value(workbook, "B9") == .number(20))
        #expect(value(workbook, "B10") == .number(3))
        #expect(value(workbook, "B11") == .number(4))
        #expect(value(workbook, "B12") == .number(0.67))
        #expect(value(workbook, "B13") == .error(.divide))
        #expect(value(workbook, "B14") == .number(0))
        #expect(value(workbook, "B15") == .error(.name))
        #expect(value(workbook, "B16") == .text("COMIDA"))
        #expect(value(workbook, "B17") == .bool(true))
    }

    @Test func conditionalSums() {
        let workbook = book([
            "A1": "Comida", "B1": "12", "A2": "Casa", "B2": "900", "A3": "comida", "B3": "8",
            "C1": "=SUMAR.SI(A1:A3;\"Comida\";B1:B3)", "C2": "=CONTAR.SI(B1:B3;\">10\")", "C3": "=SUMIF(B1:B3, \"<100\")",
        ])
        #expect(value(workbook, "C1") == .number(20))
        #expect(value(workbook, "C2") == .number(2))
        #expect(value(workbook, "C3") == .number(20))
    }

    @Test func circlesAndSheetsAndErrors() {
        let other = Sheet(name: "Gastos", cells: ["A1": SheetCell(input: "5"), "A2": SheetCell(input: "7")])
        let workbook = book(["A1": "=A2", "A2": "=A1", "B1": "=Gastos!A1+'Gastos'!A2", "B2": "=SUM(Gastos!A1:A2)", "B3": "=Nada!A1", "B4": "=1+"],
                            more: [other])
        #expect(value(workbook, "A1") == .error(.circular))
        #expect(value(workbook, "B1") == .number(12))
        #expect(value(workbook, "B2") == .number(12))
        #expect(value(workbook, "B3") == .error(.reference))
        #expect(value(workbook, "B4") == .error(.syntax))
    }

    @Test func insertingAndDeletingMoveFormulas() {
        var workbook = book(["A1": "1", "A2": "2", "A3": "3", "A4": "=SUM(A1:A3)", "B1": "=A3*2"],
                            more: [Sheet(name: "Resumen", cells: ["A1": SheetCell(input: "='Hoja 1'!A4")])])
        workbook.insertRows(sheet: 0, at: 1)
        #expect(workbook.sheets[0][CellAddress("A5")!].input == "=SUM(A1:A4)")
        #expect(workbook.sheets[0][CellAddress("B1")!].input == "=A4*2")
        #expect(workbook.sheets[1][CellAddress("A1")!].input == "='Hoja 1'!A5")
        #expect(value(workbook, "A5") == .number(6))

        workbook.deleteRows(sheet: 0, at: 3)
        #expect(workbook.sheets[0][CellAddress("A4")!].input == "=SUM(A1:A3)")
        #expect(workbook.sheets[0][CellAddress("B1")!].input == "=#REF!*2")

        workbook.insertColumns(sheet: 0, at: 0)
        #expect(workbook.sheets[0][CellAddress("B4")!].input == "=SUM(B1:B3)")
    }

    @Test func renamingASheetRewritesFormulas() {
        var workbook = book(["A1": "4"], more: [Sheet(name: "Resumen", cells: ["A1": SheetCell(input: "='Hoja 1'!A1*2")])])
        workbook.renameSheet(at: 0, to: "Datos")
        #expect(workbook.sheets[1][CellAddress("A1")!].input == "=Datos!A1*2")
        #expect(value(workbook, "A1", sheet: 1) == .number(8))
    }

    @Test func sumsOfPricesReadAsPrices() {
        let workbook = book(["A1": "$2,400", "A2": "$900", "A3": "=A1-SUM(A2:A2)", "A4": "=A3/A1", "A5": "=A3"])
        let calculator = SheetCalculator(workbook)
        #expect(calculator.format(sheet: 0, CellAddress("A3")!) == .currency)
        #expect(calculator.format(sheet: 0, CellAddress("A4")!) == .automatic)
        #expect(calculator.format(sheet: 0, CellAddress("A5")!) == .currency)
    }

    @Test func keepsOnlyWhatMattersWhenSaved() throws {
        var sheet = Sheet(name: "Hoja 1")
        sheet[CellAddress("C7")!] = SheetCell(input: "Hola", bold: true)
        sheet[CellAddress("A1")!] = SheetCell(input: "x")
        sheet[CellAddress("A1")!] = SheetCell()
        let data = try JSONEncoder().encode(Workbook(sheets: [sheet]))
        let back = try JSONDecoder().decode(Workbook.self, from: data)
        #expect(back.sheets[0].cells.count == 1)
        #expect(back.sheets[0][CellAddress("C7")!].bold)
        #expect(String(data: data, encoding: .utf8)?.contains("\"b\":true") == true)
    }

    // MARK: Many cells at once

    @Test func decimalCommas() {
        #expect(SheetNumber.parse("1,5")?.value == 1.5)
        #expect(SheetNumber.parse("1.234,5")?.value == 1234.5)
        #expect(SheetNumber.parse("1,234")?.value == 1234)
        #expect(SheetNumber.parse("0,125")?.value == 0.125)
        #expect(SheetNumber.parse("1.234.567")?.value == 1_234_567)
        let workbook = book(["A1": "2", "B1": "=A1*1,5", "B2": "=SUMA(1,5; 2)", "B3": "=SUM(1,5)"])
        #expect(value(workbook, "B1") == .number(3))
        #expect(value(workbook, "B2") == .number(3.5))
        #expect(value(workbook, "B3") == .number(6))
    }

    @Test func formulasTravel() {
        #expect(SheetFormula.translated("=A1+$B$1+C$2", columns: 1, rows: 2) == "=B3+$B$1+D$2")
        #expect(SheetFormula.translated("=SUM(Gastos!A1:A3)", columns: 0, rows: 1) == "=SUM(Gastos!A2:A4)")
        #expect(SheetFormula.translated("=A1", columns: -1, rows: 0) == "=#REF!")
        #expect(SheetFormula.standard("=SI(A1>1,5;SUMA(B1:B2);\"a;b\")") == "=IF(A1>1.5,SUM(B1:B2),\"a;b\")")
        let mentions = SheetFormula.mentions(in: "=A1+SUM(B2:C3, \"half")
        #expect(mentions.map(\.range.description) == ["A1", "B2:C3"])
        #expect(mentions[1].place == NSRange(location: 8, length: 5))
        var workbook = book(["A1": "1", "B2": "=$A$1"])
        workbook.insertRows(sheet: 0, at: 0)
        #expect(workbook.sheets[0][CellAddress("B3")!].input == "=$A$2")
    }

    @Test func fillingGoesOn() {
        var workbook = book(["A1": "1", "A2": "3", "B1": "Lunes", "C1": "Semana 1", "D1": "=A1*2", "E1": "2026-12-31", "F1": "hola", "G1": "7"])
        for column in "BCDEFG" { workbook.fill(sheet: 0, from: SheetRange("\(column)1")!, to: CellAddress("\(column)3")!) }
        workbook.fill(sheet: 0, from: SheetRange("A1:A2")!, to: CellAddress("A4")!)
        func input(_ cell: String) -> String { workbook.sheets[0][CellAddress(cell)!].input }
        #expect([input("A3"), input("A4")] == ["5", "7"])
        #expect([input("B2"), input("B3")] == ["Martes", "Miércoles"])
        #expect(input("C3") == "Semana 3")
        #expect(input("D3") == "=A3*2")
        #expect(input("E2") == "2027-01-01")
        #expect(input("F3") == "hola")
        #expect(input("G3") == "7")
        workbook.fill(sheet: 0, from: SheetRange("D1")!, to: CellAddress("E1")!)
        #expect(input("E1") == "=B1*2")
    }

    @Test func sortingKeepsRowsTogether() {
        var workbook = book(["A1": "Cosa", "B1": "Precio", "C1": "Doble", "A2": "b", "B2": "30", "C2": "=B2*2", "A3": "a", "B3": "10", "C3": "=B3*2", "A4": "c", "A5": "d", "B5": "20"])
        let range = SheetRange("A1:C5")!
        #expect(workbook.hasHeader(sheet: 0, range))
        #expect(workbook.region(sheet: 0, around: CellAddress("B3")!) == range)
        workbook.sort(sheet: 0, range, by: 1, ascending: true, keepsHeader: true)
        #expect((1...5).map { workbook.sheets[0][CellAddress("A\($0)")!].input } == ["Cosa", "a", "d", "b", "c"])
        #expect(workbook.sheets[0][CellAddress("C2")!].input == "=B2*2")
        #expect(value(workbook, "C4") == .number(60))
        workbook.sort(sheet: 0, range, by: 1, ascending: false, keepsHeader: true)
        #expect((2...5).map { workbook.sheets[0][CellAddress("A\($0)")!].input } == ["b", "d", "a", "c"])
    }

    @Test func copyingAndPasting() {
        var workbook = book(["A1": "2", "B1": "=A1*2"])
        workbook.paste(workbook.clip(sheet: 0, SheetRange("B1")!), sheet: 0, at: SheetRange("B2:B3")!)
        #expect(workbook.sheets[0][CellAddress("B3")!].input == "=A3*2")
        workbook.paste(workbook.clip(sheet: 0, SheetRange("B1")!, cut: true), sheet: 0, at: SheetRange("D4")!)
        #expect(workbook.sheets[0][CellAddress("D4")!].input == "=A1*2")
        #expect(workbook.paste(rows: SheetText.rows("a\t1\nb\t2"), sheet: 0, at: CellAddress("F1")!) == SheetRange("F1:G2"))
        #expect(SheetText.rows("\"x, y\",\"di \"\"hola\"\"\"\n1,2") == [["x, y", "di \"hola\""], ["1", "2"]])
    }

    @Test func moreFunctions() {
        let workbook = book([
            "A1": "pan", "B1": "2", "C1": "si", "A2": "leche", "B2": "5", "C2": "no", "A3": "queso", "B3": "9", "C3": "si",
            "D1": "=BUSCARV(\"Leche\";A1:C3;2)", "D2": "=XLOOKUP(\"vino\", A1:A3, B1:B3, \"nada\")", "D3": "=INDEX(B1:B3, MATCH(\"queso\", A1:A3))",
            "D4": "=SUMAR.SI.CONJUNTO(B1:B3;C1:C3;\"si\";B1:B3;\">3\")", "D5": "=CONTAR.SI.CONJUNTO(C1:C3;\"si\")", "D6": "=SUMPRODUCT(B1:B3,B1:B3)",
            "D7": "=ROUNDUP(1.1, 1)", "D8": "=K.ESIMO.MAYOR(B1:B3;2)", "D9": "=JERARQUIA(5;B1:B3)", "D10": "=UNIRCADENAS(\", \";VERDADERO;A1:A3)",
            "D11": "=FECHA(2026;14;1)", "D12": "=FIN.MES(\"2024-01-31\";1)", "D13": "=\"2026-12-21\"+14", "D14": "=DIAS(\"2026-12-31\";\"2026-12-21\")",
            "D15": "=DIASEM(\"2026-12-21\")", "D16": "=ROUND(PMT(0.05/12, 12, 1000), 2)", "D17": "=IFS(B1>3,\"alto\",B1>1,\"medio\")", "D18": "=AÑO(\"2026-12-21\")",
            "D19": "=CONTAR.SI(A1:A3;\"*e*\")", "D20": "=ROUND(STDEV(B1:B3),3)", "D21": "=EXTRAE(\"abcdef\";2;3)", "D22": "=\"2026-01-02\">\"2025-12-31\"",
        ])
        let expected: [SheetValue] = [
            .number(5), .text("nada"), .number(9), .number(9), .number(2), .number(110), .number(1.1), .number(5), .number(2), .text("pan, leche, queso"),
            .text("2027-02-01"), .text("2024-02-29"), .text("2027-01-04"), .number(10), .number(1), .number(-85.61), .text("medio"), .number(2026),
            .number(2), .number(3.512), .text("bcd"), .bool(true),
        ]
        for (index, expected) in expected.enumerated() { #expect(value(workbook, "D\(index + 1)") == expected, "D\(index + 1)") }
    }

    /// Every function in the guide exists: called with nothing it may complain, but never of its name.
    @Test func theGuideNamesRealFunctions() {
        for function in SheetFunctionGuide.all {
            for name in [function.name, function.spanish] {
                #expect(value(book(["A1": "=\(name)(1)"]), "A1") != .error(.name), "\(name)")
            }
        }
        #expect(SheetFunctionGuide.matching("su", spanish: true).first?.name == "SUM")
        #expect(SheetFunctionGuide.matching("aver", spanish: true).first?.name == "AVERAGE")
    }

    @Test func aLongRunningTotalWorksOut() {
        var sheet = Sheet(name: "Hoja 1")
        sheet[CellAddress("A1")!] = SheetCell(input: "1")
        for row in 1..<4000 { sheet[CellAddress(column: 0, row: row)] = SheetCell(input: "=A\(row)+1") }
        #expect(value(Workbook(sheets: [sheet]), "A4000") == .number(4000))
    }

    @Test func chartsAndRulesFollowTheirCells() throws {
        var workbook = book(["A1": "Mes", "B1": "Gasto", "A2": "Ene", "B2": "10", "A3": "Feb", "B3": "20"])
        workbook.sheets[0].charts = [SheetChart(range: SheetRange("A1:B3")!)]
        workbook.sheets[0].rules = [SheetRule(kind: .heat, range: SheetRange("B2:B3")!, color: .green)]
        workbook.sheets[0].frozenRows = 1
        workbook.insertRows(sheet: 0, at: 0)
        #expect(workbook.sheets[0].charts[0].range.description == "A2:B4")
        #expect(workbook.sheets[0].frozenRows == 2)
        let data = SheetCalculator(workbook).chartData(sheet: 0, workbook.sheets[0].charts[0].range)
        #expect(data == SheetChartData(labels: ["Ene", "Feb"], series: [.init(name: "Gasto", values: [10, 20])]))
        workbook.deleteRows(sheet: 0, at: 2, count: 2)
        #expect(workbook.sheets[0].rules.isEmpty)
        let back = try JSONDecoder().decode(Workbook.self, from: JSONEncoder().encode(workbook))
        #expect(back == workbook)
        let across = book(["A1": "x", "B1": "Ene", "C1": "Feb", "D1": "Mar", "A2": "Gasto", "B2": "1", "C2": "2", "D2": "3"])
        #expect(SheetCalculator(across).chartData(sheet: 0, SheetRange("A1:D2")!) == SheetChartData(labels: ["Ene", "Feb", "Mar"], series: [.init(name: "Gasto", values: [1, 2, 3])]))
    }

    @Test func excelThereAndBack() throws {
        var workbook = book(["A1": "Precio & más", "A2": "€12", "A3": "=SUMA(A2:A2)*1,5", "B1": "2026-12-21", "B2": "VERDADERO"], more: [Sheet(name: "Otra")])
        workbook.sheets[0][CellAddress("A1")!].bold = true
        workbook.sheets[0].frozenRows = 1
        workbook.sheets[0].widths = ["A": 210]
        let data = workbook.xlsx()
        // Our own files aren't compressed.
        let back = try Workbook(xlsx: data) { data, _ in data }
        let sheet = back.sheets[0]
        #expect(back.sheets.map(\.name) == ["Hoja 1", "Otra"])
        #expect(sheet[CellAddress("A1")!].input == "Precio & más" && sheet[CellAddress("A1")!].bold)
        #expect(sheet[CellAddress("A2")!].input == "12" && sheet[CellAddress("A2")!].currency == "EUR")
        #expect(sheet[CellAddress("A3")!].input == "=SUM(A2:A2)*1.5")
        #expect(sheet[CellAddress("B1")!].input == "2026-12-21")
        #expect(sheet[CellAddress("B2")!].input == "TRUE")
        #expect(sheet.frozenRows == 1 && sheet.widths["A"] == 210)
        #expect(throws: Workbook.FileProblem.notASpreadsheet) { try Workbook(xlsx: Data("no".utf8)) { data, _ in data } }
        try data.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("jotfolk-prueba.xlsx"))
    }
}
