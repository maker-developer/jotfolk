import Foundation
import Testing
@testable import JotfolkCore

struct DatabaseWorkTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }()
    /// A Monday.
    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 10))! }
    func day(_ year: Int, _ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day))! }

    let food = PropertyOption(id: "food", name: "Comida", color: .green)
    let doing = PropertyOption(id: "doing", name: "En curso", color: .blue, group: .inProgress)
    let kind = UUID(), status = UUID(), when = UUID(), price = UUID(), tags = UUID(), mail = UUID()
    var fields: [QuickRow.Field] {
        [
            .init(id: kind, name: "Tipo", type: .select, options: [food]),
            .init(id: status, name: "Estado", type: .status, options: [doing]),
            .init(id: when, name: "Fecha", type: .date),
            .init(id: price, name: "Precio", type: .number),
            .init(id: tags, name: "Etiquetas", type: .multiSelect),
            .init(id: mail, name: "Correo", type: .text),
        ]
    }
    func read(_ text: String, keeping: Set<String> = []) -> QuickRow {
        QuickRow.read(text, fields: fields, keeping: keeping, now: now, calendar: calendar)
    }

    @Test func aLineBecomesARow() {
        let row = read("Cena con Ana el viernes #comida 26,50€ #En curso")
        #expect(row.title == "Cena con Ana")
        let values = Dictionary(uniqueKeysWithValues: row.found.map { ($0.property, $0.value) })
        #expect(values[kind]?.optionIDs == ["food"])
        #expect(values[status]?.optionIDs == ["doing"])
        #expect(values[price]?.number == 26.5)
        #expect(values[when]?.date == day(2026, 12, 25))
    }

    @Test func wordsKeptStayInTheTitle() {
        #expect(read("Comprar para mañana").title == "Comprar")
        let kept = read("Comprar para mañana", keeping: ["para mañana"])
        #expect(kept.title == "Comprar para mañana" || kept.found.allSatisfy { $0.words != "para mañana" })
        #expect(read("Llamar a la tía 3 veces").title == "Llamar a la tía 3 veces")
    }

    @Test func propertiesByNameAndNewTags() {
        let row = read("Silla precio 40 estado: en curso #urgente ana@casa.es")
        #expect(row.title == "Silla")
        #expect(row.found.first { $0.property == price }?.value.number == 40)
        #expect(row.found.first { $0.property == status }?.value.optionIDs == ["doing"])
        #expect(row.found.first { $0.property == tags }?.newOption == "urgente")
        #expect(row.found.first { $0.property == mail }?.value.text == "ana@casa.es")
    }

    @Test func daysAsPeopleWriteThem() {
        func said(_ text: String) -> Date? {
            QuickDay.read(text.split(separator: " ").map(String.init), at: 0, now: now, calendar: calendar)?.date
        }
        #expect(said("hoy") == day(2026, 12, 21))
        #expect(said("pasado mañana") == day(2026, 12, 23))
        #expect(said("lunes") == day(2026, 12, 28))
        #expect(said("15 de enero") == day(2027, 1, 15))
        #expect(said("el 15/1") == day(2027, 1, 15))
        #expect(said("3 febrero 2028") == day(2028, 2, 3))
        #expect(said("jan 15") == day(2027, 1, 15))
        #expect(said("en 2 semanas") == day(2027, 1, 4))
        #expect(said("31/2") == nil)
        #expect(said("marzo") == nil)
        #expect(said("para") == nil)
    }

    @Test func aTableBecomesTypedColumns() throws {
        let plan = try #require(TablePlan(rows: [
            ["Cliente", "Alta", "Paga", "Plan", "Teléfono", "Activo", "Descuento"],
            ["Ana", "03/02/2026", "1.200,50 €", "Pro", "600111222", "Sí", "10%"],
            ["Luis", "15/02/2026", "90 €", "Básico", "0034611", "No", "5%"],
            ["Marta", "28/02/2026", "45,5 €", "Pro", "611222333", "Sí", ""],
            ["Pau", "01/03/2026", "", "Pro", "", "No", "0%"],
        ]))
        #expect(plan.titleName == "Cliente")
        #expect(plan.rows.count == 4)
        #expect(plan.columns.map(\.type) == [.date, .number, .select, .text, .checkbox, .number])
        #expect(plan.columns[1].number?.currency == "EUR")
        #expect(plan.columns[1].value(of: "1.200,50 €").number == 1200.5)
        #expect(plan.columns[5].value(of: "10%").number == 10)
        #expect(plan.columns[2].options == ["Pro", "Básico"])
        let alta = try #require(plan.columns[0].value(of: "03/02/2026").date)
        #expect(Calendar.current.dateComponents([.month, .day], from: alta) == DateComponents(month: 2, day: 3))
        #expect(TablePlan(rows: [["", " "]]) == nil)
    }

    @Test func aSheetIsReadWithItsFormulasDone() throws {
        var sheet = Sheet(name: "Gastos")
        for (r, row) in [["Qué", "Precio", "Con IVA"], ["Pan", "2 €", "=B2*1.5"], ["Vino", "10 €", "=B3*1.5"]].enumerated() {
            for (c, text) in row.enumerated() { sheet[CellAddress(column: c, row: r)] = SheetCell(input: text) }
        }
        let plan = try #require(TablePlan(Workbook(sheets: [sheet])))
        #expect(plan.titleName == "Qué")
        #expect(plan.columns.map(\.type) == [.number, .number])
        #expect(plan.columns[1].value(of: plan.rows[1][2]).number == 15)
    }

    /// A summary next to the table and a title over it stay out of the database.
    @Test func onlyTheMainTableIsRead() throws {
        let plan = try #require(TablePlan(rows: [
            ["Gastos de marzo", "", "", "", "", ""],
            ["Fecha", "Qué", "Tipo", "Precio", "", "Tipo", "Total"],
            ["2026-03-01", "Pan", "Comida", "2 €", "", "Comida", "22"],
            ["2026-03-02", "Bus", "Transporte", "5 €", "", "Transporte", "5"],
            ["2026-03-03", "Cena", "Comida", "20 €"],
            ["2026-03-04", "Cine", "Ocio", "9 €"],
            ["", "", "", "", "", "Todo", "27"],
        ]))
        #expect(plan.titleName == "Qué")
        #expect(plan.columns.map(\.name) == ["Fecha", "Tipo", "Precio"])
        #expect(plan.columns.map(\.type) == [.date, .select, .number])
        #expect(plan.rows.count == 4)
    }

    @Test func numbersWithALook() {
        let spain = Locale(identifier: "es_ES")
        #expect(NumberLook(.percent).text(45, locale: spain) == "45 %")
        #expect(NumberLook(.currency, currency: "EUR").text(12, locale: spain).contains("€"))
        #expect(NumberLook(.bar, top: 50).share(25) == 0.5)
        var config = PropertyConfig()
        config.number = NumberLook(.stars)
        #expect(PropertyConfig.decode(config.encoded()).number?.style == .stars)
    }

    /// Formulas read databases by name. The source is shared, so it's set in one test only.
    @Test func formulasReadADatabase() {
        SheetTables.source = { name in
            name == "Gastos" ? SheetTable(columns: ["Nombre", "Tipo", "Precio"], rows: [
                [.text("Pan"), .text("Comida"), .number(2)], [.text("Bus"), .text("Transporte"), .number(5)], [.text("Cena"), .text("Comida"), .number(20)],
            ]) : nil
        }
        defer { SheetTables.source = nil }
        var sheet = Sheet(name: "A")
        let formulas = [
            "=SUMA(BASE(\"Gastos\";\"precio\"))", "=SUMAR.SI(BASE(\"Gastos\";\"Tipo\");\"Comida\";BASE(\"Gastos\";\"Precio\"))",
            "=BUSCARX(\"Bus\";BASE(\"Gastos\";\"Nombre\");BASE(\"Gastos\";\"Precio\"))", "=SUMA(BASE(\"Otra\";\"Precio\"))",
        ]
        for (row, formula) in formulas.enumerated() { sheet[CellAddress(column: 0, row: row)] = SheetCell(input: formula) }
        let calculator = SheetCalculator(Workbook(sheets: [sheet]))
        let values = formulas.indices.map { calculator.value(sheet: 0, CellAddress(column: 0, row: $0)) }
        #expect(values == [.number(27), .number(22), .number(5), .error(.reference)])
    }
}
