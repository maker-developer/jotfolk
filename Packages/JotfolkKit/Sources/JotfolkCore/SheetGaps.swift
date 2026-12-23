import Foundation

/// A total that stops short: a number sits right after the cells it adds up, before the total itself,
/// and the formula doesn't count it. It's the commonest slip in a sheet, and rereading the total
/// never shows it, since the wrong number is there each time.
public struct SheetGap: Hashable, Sendable {
    public var sheet: String
    /// Where the total is, and what it says.
    public var total: CellAddress
    public var formula: String
    /// The first cell left out, what it shows and what it's called in its row or column.
    public var missed: CellAddress
    public var shows: String
    public var label: String

    public static func find(in book: Workbook, today: Date = .now) -> [SheetGap] {
        let calculator = SheetCalculator(book, today: today)
        return book.sheets.indices.flatMap { index -> [SheetGap] in
            let sheet = book.sheets[index]
            return sheet.cells.keys.compactMap(CellAddress.init).sorted().compactMap { total in
                let formula = sheet[total].input
                guard formula.hasPrefix("="), let missed = missed(by: formula, at: total, in: sheet),
                      case .number = calculator.value(sheet: index, missed) else { return nil }
                return SheetGap(sheet: sheet.name, total: total, formula: formula, missed: missed,
                                shows: calculator.display(sheet: index, missed), label: label(of: missed, isRow: missed.row != total.row, in: sheet))
            }
        }
    }

    /// The cell after the added range, when it stands between the range and its total, isn't in the
    /// formula some other way, and isn't a total of its own.
    private static func missed(by formula: String, at total: CellAddress, in sheet: Sheet) -> CellAddress? {
        let text = formula.uppercased().replacingOccurrences(of: "$", with: "")
        let used = text.matches(of: #/(?:^|[^A-Z0-9!:'])([A-Z]{1,3}[0-9]+(?::[A-Z]{1,3}[0-9]+)?)(?![A-Z0-9(:!])/#).compactMap { SheetRange(String($0.output.1)) }
        for sum in text.matches(of: #/(?:SUM|SUMA|AVERAGE|PROMEDIO)\(([^()]*)\)/#) {
            for part in sum.output.1.split(whereSeparator: { ",;".contains($0) }) where part.contains(":") {
                guard let range = SheetRange(part.trimmingCharacters(in: .whitespaces)) else { continue }
                let next: CellAddress
                if range.low.column == range.high.column, range.low.row < range.high.row, total.column == range.low.column, total.row > range.high.row + 1 {
                    next = CellAddress(column: range.low.column, row: range.high.row + 1)
                } else if range.low.row == range.high.row, range.low.column < range.high.column, total.row == range.low.row, total.column > range.high.column + 1 {
                    next = CellAddress(column: range.high.column + 1, row: range.low.row)
                } else { continue }
                let input = sheet[next].input.uppercased()
                let isTotal = input.hasPrefix("=") && input.contains(#/(SUM|SUMA|AVERAGE|PROMEDIO|SUBTOTAL)\(/#)
                let isUsed = used.contains { ($0.low.column...$0.high.column).contains(next.column) && ($0.low.row...$0.high.row).contains(next.row) }
                if !input.isEmpty, !isTotal, !isUsed { return next }
            }
        }
        return nil
    }

    /// The words that name it: the nearest ones to its left, or over it.
    private static func label(of cell: CellAddress, isRow: Bool, in sheet: Sheet) -> String {
        let places = isRow ? (0..<cell.column).reversed().map { CellAddress(column: $0, row: cell.row) } : (0..<cell.row).reversed().map { CellAddress(column: cell.column, row: $0) }
        return places.lazy.map { sheet[$0].input }.first { !$0.isEmpty && !$0.hasPrefix("=") && SheetNumber.parse($0) == nil } ?? ""
    }
}
