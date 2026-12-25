import JotfolkCore
import JotfolkDesign
import SwiftUI

/// Ready-made sheets offered on an empty one: filled with an example, their formulas working.
enum SheetStarter: CaseIterable, Identifiable {
    case budget, expenses, grades, stock

    var id: Self { self }

    var name: LocalizedStringKey {
        switch self {
        case .budget: "Budget"
        case .expenses: "Expenses"
        case .grades: "Grades"
        case .stock: "Stock"
        }
    }

    var title: String {
        switch self {
        case .budget: String(localized: "Budget")
        case .expenses: String(localized: "Expenses")
        case .grades: String(localized: "Grades")
        case .stock: String(localized: "Stock")
        }
    }

    var glyph: Glyph {
        switch self {
        case .budget: .chartDonut
        case .expenses: .barChart
        case .grades: .graduationCap
        case .stock: .bag
        }
    }

    var paint: OptionColor {
        switch self {
        case .budget: .green
        case .expenses: .orange
        case .grades: .blue
        case .stock: .purple
        }
    }

    /// The sheet, its words in the app's language and its formulas in English names, which
    /// every device reads.
    func sheet() -> Sheet {
        func say(_ english: String, _ spanish: String) -> String { SheetWords.isSpanish ? spanish : english }
        var sheet = Sheet(name: title)
        func put(_ rows: [[String]], from row: Int = 0) {
            for (r, values) in rows.enumerated() {
                for (c, text) in values.enumerated() where !text.isEmpty { sheet[CellAddress(column: c, row: row + r)].input = text }
            }
        }
        func style(_ range: String, _ change: (inout SheetCell) -> Void) {
            for address in SheetRange(range)?.cells ?? [] {
                var cell = sheet[address]
                change(&cell)
                sheet[address] = cell
            }
        }
        func header(_ range: String) { style(range) { $0.bold = true; $0.fill = paint } }
        let gap = Double(SheetLayout.rowHeight)

        switch self {
        case .budget:
            put([
                [say("Item", "Concepto"), say("Planned", "Previsto"), say("Real", "Real"), say("Left", "Queda")],
                [say("Home", "Casa"), "700", "700", "=B2-C2"],
                [say("Food", "Comida"), "300", "265", "=B3-C3"],
                [say("Transport", "Transporte"), "80", "95", "=B4-C4"],
                [say("Leisure", "Ocio"), "120", "60", "=B5-C5"],
                [say("Savings", "Ahorro"), "200", "200", "=B6-C6"],
                [say("Total", "Total"), "=SUM(B2:B6)", "=SUM(C2:C6)", "=SUM(D2:D6)"],
            ])
            header("A1:D1")
            style("B2:D7") { $0.format = .currency; $0.decimals = 0 }
            style("A7:D7") { $0.bold = true }
            sheet.widths = ["A": 124, "B": 92, "C": 92, "D": 92]
            sheet.charts = [SheetChart(kind: .donut, title: say("Where it goes", "En qué se va"), range: SheetRange("A2:B6")!, x: 8, y: gap * 8)]
        case .expenses:
            let today = SheetDate.parse(Date.now.formatted(.iso8601.year().month().day())) ?? 46_000
            put([
                [say("Date", "Fecha"), say("What", "Qué"), say("Kind", "Tipo"), say("Price", "Precio")],
                [SheetDate.iso(today - 3), say("Groceries", "Compra"), say("Food", "Comida"), "42.50"],
                [SheetDate.iso(today - 2), say("Bus pass", "Bono bus"), say("Transport", "Transporte"), "20"],
                [SheetDate.iso(today - 1), say("Cinema", "Cine"), say("Leisure", "Ocio"), "9.80"],
                [SheetDate.iso(today), say("Dinner", "Cena"), say("Food", "Comida"), "26"],
            ])
            put([
                ["", "", "", "", "", say("Kind", "Tipo"), say("Total", "Total")],
                ["", "", "", "", "", say("Food", "Comida"), "=SUMIF(C$2:C$100;F2;D$2:D$100)"],
                ["", "", "", "", "", say("Transport", "Transporte"), "=SUMIF(C$2:C$100;F3;D$2:D$100)"],
                ["", "", "", "", "", say("Leisure", "Ocio"), "=SUMIF(C$2:C$100;F4;D$2:D$100)"],
                ["", "", "", "", "", say("Everything", "Todo"), "=SUM(D2:D100)"],
            ])
            header("A1:D1")
            header("F1:G1")
            style("A2:A40") { $0.format = .date }
            style("D2:D40") { $0.format = .currency }
            style("G2:G5") { $0.format = .currency }
            style("F5:G5") { $0.bold = true }
            sheet.widths = ["A": 104, "B": 112, "C": 96, "D": 84, "E": 40]
            sheet.frozenRows = 1
            sheet.rules = [SheetRule(kind: .bars, range: SheetRange("G2:G4")!, color: .orange)]
            sheet.charts = [SheetChart(kind: .bars, title: say("By kind", "Por tipo"), range: SheetRange("F1:G4")!, x: 8, y: gap * 7)]
        case .grades:
            put([
                [say("Subject", "Asignatura"), say("Exam 1", "Examen 1"), say("Exam 2", "Examen 2"), say("Work", "Trabajo"), say("Final", "Final"), say("Result", "Resultado")],
                [say("Maths", "Matemáticas"), "7.5", "8", "9"], [say("Language", "Lengua"), "6", "7", "8.5"],
                [say("History", "Historia"), "4", "5", "4.5"], [say("Science", "Ciencias"), "9", "8.5", "10"],
            ])
            for row in 2...5 { put([["", "", "", "", "=ROUND(B\(row)*0.4+C\(row)*0.4+D\(row)*0.2;1)", "=IF(E\(row)>=5;\"\(say("Pass", "Aprobado"))\";\"\(say("Fail", "Suspenso"))\")"]], from: row - 1) }
            put([[say("Average", "Media"), "=AVERAGE(B2:B5)", "=AVERAGE(C2:C5)", "=AVERAGE(D2:D5)", "=AVERAGE(E2:E5)"]], from: 5)
            header("A1:F1")
            style("B6:E6") { $0.decimals = 1 }
            style("A6:F6") { $0.bold = true }
            sheet.widths = ["A": 124, "B": 84, "C": 84, "D": 80, "E": 70, "F": 104]
            sheet.frozenColumns = 1
            sheet.rules = [SheetRule(kind: .heat, range: SheetRange("E2:E5")!, color: .green)]
        case .stock:
            put([
                [say("Product", "Producto"), say("Units", "Unidades"), say("Price", "Precio"), say("Value", "Valor"), say("Order?", "¿Pedir?")],
                [say("Notebooks", "Cuadernos"), "24", "3.50", "=B2*C2"], [say("Pencils", "Lápices"), "8", "0.90", "=B3*C3"],
                [say("Brushes", "Pinceles"), "15", "4.20", "=B4*C4"], [say("Watercolours", "Acuarelas"), "3", "18", "=B5*C5"],
                [say("Total", "Total"), "=SUM(B2:B5)", "", "=SUM(D2:D5)"],
            ])
            for row in 2...5 { put([["", "", "", "", "=IF(B\(row)<10;\"\(say("Yes", "Sí"))\";\"\")"]], from: row - 1) }
            header("A1:E1")
            style("C2:D6") { $0.format = .currency }
            style("A6:E6") { $0.bold = true }
            style("E2:E5") { $0.align = .center; $0.ink = .red; $0.bold = true }
            sheet.widths = ["A": 124, "B": 92, "C": 88, "D": 96, "E": 80]
            sheet.rules = [SheetRule(kind: .bars, range: SheetRange("B2:B5")!, color: .purple)]
            sheet.frozenRows = 1
        }
        return sheet
    }
}

/// Over an empty sheet's lower half: start from an example or a file. Gone at the first cell
/// written.
struct SheetStartersCard: View {
    let onPick: (SheetStarter) -> Void
    let onImport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Tap a cell and write, or start from here")
                .font(.system(size: Theme.Size.label, weight: .medium))
                .foregroundStyle(Theme.graphite)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
                ForEach(Array(SheetStarter.allCases.enumerated()), id: \.element) { index, starter in
                    Button { onPick(starter) } label: {
                        StarterTile(glyph: starter.glyph, name: starter.name, paint: starter.paint.chart, variant: index)
                    }
                    .jfArrival(index, rise: 8)
                }
                Button(action: onImport) { StarterTile(glyph: .upload, name: "Excel or CSV", paint: OptionColor.gray.chart, variant: 1) }
                    .jfArrival(4, rise: 8)
            }
            .buttonStyle(.pressable)
        }
        .startersCard()
    }
}

/// An example to start from: its icon over a watercolour stain, and its name.
struct StarterTile: View {
    let glyph: Glyph
    let name: LocalizedStringKey
    let paint: Color
    let variant: Int

    var body: some View {
        VStack(spacing: 6) {
            GlyphIcon(glyph, size: 24, weight: GlyphStroke.control)
                .foregroundStyle(Theme.ink)
                .frame(width: 52, height: 48)
                .background { InkBlob(variant: variant).fill(paint.opacity(0.26)) }
            Text(name)
                .font(.system(size: Theme.Size.note, weight: .medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }
}

extension View {
    /// The card the examples come on, over the lower half of an empty sheet or database.
    func startersCard() -> some View {
        padding(Theme.Space.l)
            .background(Theme.card, in: .rect(cornerRadius: Theme.Radius.panel))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.panel).strokeBorder(Theme.line, lineWidth: 1) }
            .jfShadow(.resting)
            .frame(maxWidth: 520)
            .padding(Theme.Space.m)
    }
}
