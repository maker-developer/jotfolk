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
}
