import Foundation

// What a person does to many cells at once: choosing a block, filling, sorting, copying,
// charting and colouring by value.

/// A block of cells, from its top left to its bottom right. Written "A1:C4", or "A1".
public struct SheetRange: Hashable, Sendable, CustomStringConvertible, Codable {
    public let low: CellAddress
    public let high: CellAddress

    public init(_ a: CellAddress, _ b: CellAddress) {
        low = CellAddress(column: min(a.column, b.column), row: min(a.row, b.row))
        high = CellAddress(column: max(a.column, b.column), row: max(a.row, b.row))
    }

    public init(_ cell: CellAddress) { self.init(cell, cell) }

    public init?(_ text: String) {
        let parts = text.split(separator: ":").map { CellAddress(String($0)) }
        guard (1...2).contains(parts.count), let first = parts[0], let last = parts.last! else { return nil }
        self.init(first, last)
    }

    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let range = SheetRange(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: text))
        }
        self = range
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    public var description: String { isSingle ? low.description : "\(low):\(high)" }
    public var isSingle: Bool { low == high }
    public var rows: ClosedRange<Int> { low.row...high.row }
    public var columns: ClosedRange<Int> { low.column...high.column }
    public var count: Int { rows.count * columns.count }
    public func contains(_ cell: CellAddress) -> Bool { rows.contains(cell.row) && columns.contains(cell.column) }

    /// Every cell, row by row.
    public var cells: [CellAddress] {
        rows.flatMap { row in columns.map { CellAddress(column: $0, row: row) } }
    }
}

/// A chart of some cells, laid over the sheet at a cell.
public struct SheetChart: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case bars, line, area, donut }

    public var id: String
    public var kind: Kind
    public var title: String
    public var range: SheetRange
    /// Its top left corner, in points from the sheet's own.
    public var x: Double
    public var y: Double

    public init(id: String = UUID().uuidString, kind: Kind = .bars, title: String = "", range: SheetRange, x: Double = 0, y: Double = 0) {
        self.id = id
        self.kind = kind
        self.title = title
        self.range = range
        self.x = x
        self.y = y
    }
}

/// What a chart draws: a label per point, and one or more named lines of numbers.
public struct SheetChartData: Equatable, Sendable {
    public struct Series: Equatable, Sendable {
        public var name: String
        public var values: [Double?]
        public init(name: String, values: [Double?]) { self.name = name; self.values = values }
    }
    public var labels: [String]
    public var series: [Series]
    public init(labels: [String], series: [Series]) { self.labels = labels; self.series = series }
    public var isEmpty: Bool { series.allSatisfy { $0.values.allSatisfy { $0 == nil } } }
}

/// Cells coloured by their number: a bar behind each, or a wash that deepens.
public struct SheetRule: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case bars, heat }
    public var id: String
    public var kind: Kind
    public var range: SheetRange
    public var color: OptionColor

    public init(id: String = UUID().uuidString, kind: Kind, range: SheetRange, color: OptionColor) {
        self.id = id
        self.kind = kind
        self.range = range
        self.color = color
    }
}

/// The numbers of a block, added up.
public struct SheetSummary: Equatable, Sendable {
    public var numbers = 0
    public var filled = 0
    public var sum = 0.0
    public var low = 0.0
    public var high = 0.0
    public init() {}
    public var average: Double { numbers == 0 ? 0 : sum / Double(numbers) }
}

/// Cells taken from a sheet, to put somewhere else.
public struct SheetClip: Equatable, Sendable {
    public var range: SheetRange
    public var cells: [[SheetCell]]
    /// The values as shown, with tabs between: what other apps paste.
    public var text: String
    public var isCut: Bool
}

// MARK: - References

extension SheetFormula {
    /// A cell written with the "$" its reference had: "$B$2" moved a row down is "$B$3".
    static func written(_ address: CellAddress, like original: String) -> String {
        (original.hasPrefix("$") ? "$" : "") + CellAddress.columnName(address.column)
            + (original.dropFirst().contains("$") ? "$" : "") + String(address.row + 1)
    }

    /// The formula as it reads some cells away: its cells move along, except those fixed with
    /// "$". One that falls off the sheet becomes #REF!.
    public static func translated(_ input: String, columns: Int, rows: Int) -> String {
        guard input.hasPrefix("="), columns != 0 || rows != 0 else { return input }
        let body = String(input.dropFirst())
        guard let located = try? tokens(body) else { return input }
        var result = body
        for item in located.reversed() {
            guard case .reference = item.token else { continue }
            let original = String(body[item.range])
            let prefix = original.lastIndex(of: "!").map { String(original[...$0]) } ?? ""
            let moved = original.dropFirst(prefix.count).split(separator: ":").map { piece -> String? in
                let piece = String(piece)
                guard var address = CellAddress(piece) else { return nil }
                if !piece.hasPrefix("$") { address.column += columns }
                if !piece.dropFirst().contains("$") { address.row += rows }
                return address.column >= 0 && address.row >= 0 ? written(address, like: piece) : nil
            }
            result.replaceSubrange(item.range, with: moved.contains(nil) ? SheetError.reference.rawValue : prefix + moved.compactMap { $0 }.joined(separator: ":"))
        }
        return "=" + result
    }

    /// Where a formula names cells, for colouring them as it's written. The places count the
    /// "=" and are in UTF-16, as text fields do.
    public struct Mention: Equatable, Sendable {
        public var sheet: String?
        public var range: SheetRange
        public var place: NSRange
    }

    public static func mentions(in input: String) -> [Mention] {
        guard input.hasPrefix("=") else { return [] }
        var body = String(input.dropFirst())
        // Half written, a formula often can't be read whole: read as far as it can.
        var found = try? tokens(body)
        while found == nil, !body.isEmpty {
            body.removeLast()
            found = try? tokens(body)
        }
        return (found ?? []).compactMap { item in
            guard case .reference(let sheet, let from, let to) = item.token else { return nil }
            let place = NSRange(item.range, in: body)
            return Mention(sheet: sheet, range: SheetRange(from, to ?? from), place: NSRange(location: place.location + 1, length: place.length))
        }
    }

    /// The formula in the words every spreadsheet reads: English names, commas between values,
    /// points in decimals.
    public static func standard(_ input: String) -> String {
        guard input.hasPrefix("=") else { return input }
        let body = String(input.dropFirst())
        guard let located = try? tokens(body) else { return input }
        var result = body
        for item in located.reversed() {
            switch item.token {
            case .number(let value): result.replaceSubrange(item.range, with: SheetNumber.plain(value))
            case .separator: result.replaceSubrange(item.range, with: ",")
            case .op(let op): result.replaceSubrange(item.range, with: op)
            case .name(let name): result.replaceSubrange(item.range, with: SheetFunctions.known(name) == "VERDADERO" ? "TRUE" : SheetFunctions.known(name) == "FALSO" ? "FALSE" : SheetFunctions.known(name))
            default: continue
            }
        }
        return "=" + result
    }
}

// MARK: - Many cells at once

extension Workbook {
    /// Changes each cell of a block.
    public mutating func edit(sheet index: Int, _ range: SheetRange, _ change: (inout SheetCell) -> Void) {
        guard sheets.indices.contains(index) else { return }
        for address in range.cells {
            var cell = sheets[index][address]
            change(&cell)
            sheets[index][address] = cell
        }
    }

    /// Carries a block on into the cells past it, up to `end`: formulas move along, numbers in
    /// steps keep stepping, days and months follow on, "Week 1" becomes "Week 2", and the
    /// rest repeats.
    public mutating func fill(sheet index: Int, from source: SheetRange, to end: CellAddress) {
        guard sheets.indices.contains(index), !source.contains(end) else { return }
        let below = end.row - source.high.row, above = source.low.row - end.row
        let right = end.column - source.high.column, left = source.low.column - end.column
        let vertical = max(below, above) >= max(right, left)
        let forward = vertical ? below >= above : right >= left
        let count = vertical ? max(below, above) : max(right, left)
        guard count > 0 else { return }
        let sheet = sheets[index]
        for line in vertical ? source.columns : source.rows {
            func address(_ step: Int) -> CellAddress {
                vertical ? CellAddress(column: line, row: step) : CellAddress(column: step, row: line)
            }
            let steps = Array(vertical ? source.rows : source.columns)
            let ordered = forward ? steps : steps.reversed()
            let cells = ordered.map { sheet[address($0)] }
            let series = SheetSeries(cells.map(\.input))
            for k in 0..<count {
                let from = ordered[k % ordered.count]
                let to = ordered.last! + (forward ? k + 1 : -(k + 1))
                var cell = cells[k % cells.count]
                if cell.input.hasPrefix("=") {
                    cell.input = SheetFormula.translated(cell.input, columns: vertical ? 0 : to - from, rows: vertical ? to - from : 0)
                } else if let next = series.value(k) {
                    if cell.format == .automatic, let format = SheetNumber.parse(cell.input)?.format, format != .automatic {
                        cell.format = format
                        cell.currency = SheetNumber.currency(in: cell.input)
                    }
                    cell.input = next
                }
                sheets[index][address(to)] = cell
            }
        }
    }

    /// Puts a block's rows in the order of one of its columns: numbers, then words, blanks
    /// always last. A formula goes on reading its own row.
    public mutating func sort(sheet index: Int, _ range: SheetRange, by column: Int, ascending: Bool, keepsHeader: Bool) {
        guard sheets.indices.contains(index), range.columns.contains(column) else { return }
        let first = range.low.row + (keepsHeader ? 1 : 0)
        guard first < range.high.row else { return }
        let calculator = SheetCalculator(self)
        let rows = Array(first...range.high.row)
        let keys = Dictionary(uniqueKeysWithValues: rows.map { ($0, calculator.value(sheet: index, CellAddress(column: column, row: $0))) })
        func rank(_ value: SheetValue) -> Int {
            switch value {
            case .number: 0
            case .text(let text): text.isEmpty ? 4 : 1
            case .bool: 2
            case .error: 3
            case .empty: 4
            }
        }
        let sorted = rows.sorted { a, b in
            let x = keys[a]!, y = keys[b]!
            let (i, j) = (rank(x), rank(y))
            if i != j { return i == 4 || j == 4 ? i < j : (ascending ? i < j : i > j) }
            let order: ComparisonResult
            if case .number(let p) = x, case .number(let q) = y {
                order = p < q ? .orderedAscending : p > q ? .orderedDescending : .orderedSame
            } else if let p = SheetDate.day(x), let q = SheetDate.day(y) {
                order = p < q ? .orderedAscending : p > q ? .orderedDescending : .orderedSame
            } else {
                order = x.text.localizedStandardCompare(y.text)
            }
            if order == .orderedSame { return a < b }
            return (order == .orderedAscending) == ascending
        }
        let before = sheets[index]
        for (to, from) in zip(rows, sorted) where to != from {
            for column in range.columns {
                var cell = before[CellAddress(column: column, row: from)]
                cell.input = SheetFormula.translated(cell.input, columns: 0, rows: to - from)
                sheets[index][CellAddress(column: column, row: to)] = cell
            }
        }
    }

    /// Whether a block's first row names its columns: words over numbers, or in bold over
    /// rows that aren't.
    public func hasHeader(sheet index: Int, _ range: SheetRange) -> Bool {
        guard sheets.indices.contains(index), range.rows.count > 1 else { return false }
        let calculator = SheetCalculator(self)
        let top = range.columns.map { CellAddress(column: $0, row: range.low.row) }
        let filled = top.filter { calculator.value(sheet: index, $0) != .empty }
        guard !filled.isEmpty, !filled.contains(where: { calculator.isNumber(sheet: index, $0) }) else { return false }
        return filled.contains { cell in
            let under = CellAddress(column: cell.column, row: cell.row + 1)
            return calculator.isNumber(sheet: index, under) || (sheets[index][cell].bold && !sheets[index][under].bold)
        }
    }

    /// The filled cells that touch this one, as one block.
    public func region(sheet index: Int, around cell: CellAddress) -> SheetRange {
        guard sheets.indices.contains(index) else { return SheetRange(cell) }
        let sheet = sheets[index]
        var range = SheetRange(cell)
        func filled(_ rows: ClosedRange<Int>, _ columns: ClosedRange<Int>) -> Bool {
            rows.contains { row in columns.contains { column in row >= 0 && column >= 0 && !sheet[CellAddress(column: column, row: row)].input.isEmpty } }
        }
        var grew = true
        while grew {
            grew = false
            let wide = max(range.low.column - 1, 0)...(range.high.column + 1)
            if range.low.row > 0, filled(range.low.row - 1...range.low.row - 1, wide) {
                range = SheetRange(CellAddress(column: range.low.column, row: range.low.row - 1), range.high); grew = true
            }
            if range.high.row + 1 < Sheet.maxRows, filled(range.high.row + 1...range.high.row + 1, wide) {
                range = SheetRange(range.low, CellAddress(column: range.high.column, row: range.high.row + 1)); grew = true
            }
            if range.low.column > 0, filled(range.rows, range.low.column - 1...range.low.column - 1) {
                range = SheetRange(CellAddress(column: range.low.column - 1, row: range.low.row), range.high); grew = true
            }
            if range.high.column + 1 < Sheet.maxColumns, filled(range.rows, range.high.column + 1...range.high.column + 1) {
                range = SheetRange(range.low, CellAddress(column: range.high.column + 1, row: range.high.row)); grew = true
            }
        }
        return range
    }

    // MARK: Copying

    public func clip(sheet index: Int, _ range: SheetRange, cut: Bool = false) -> SheetClip {
        let calculator = SheetCalculator(self)
        return SheetClip(
            range: range,
            cells: range.rows.map { row in range.columns.map { sheets[index][CellAddress(column: $0, row: row)] } },
            text: range.rows.map { row in
                range.columns.map { calculator.display(sheet: index, CellAddress(column: $0, row: row)) }.joined(separator: "\t")
            }.joined(separator: "\n"),
            isCut: cut
        )
    }

    /// Puts copied cells at `cell`; one copied cell fills all of `target`. Answers what it covered.
    @discardableResult
    public mutating func paste(_ clip: SheetClip, sheet index: Int, at target: SheetRange) -> SheetRange {
        let height = clip.cells.count, width = clip.cells.first?.count ?? 0
        guard sheets.indices.contains(index), height > 0, width > 0 else { return target }
        // A block pastes as often as it fits in the cells chosen.
        let down = target.rows.count % height == 0 ? target.rows.count / height : 1
        let across = target.columns.count % width == 0 ? target.columns.count / width : 1
        let start = target.low
        for row in 0..<(height * down) {
            for column in 0..<(width * across) {
                let to = CellAddress(column: start.column + column, row: start.row + row)
                guard to.row < Sheet.maxRows, to.column < Sheet.maxColumns else { continue }
                var cell = clip.cells[row % height][column % width]
                if !clip.isCut {
                    cell.input = SheetFormula.translated(cell.input, columns: to.column - clip.range.low.column - column % width,
                                                         rows: to.row - clip.range.low.row - row % height)
                }
                sheets[index][to] = cell
            }
        }
        return SheetRange(start, CellAddress(column: min(start.column + width * across, Sheet.maxColumns) - 1,
                                             row: min(start.row + height * down, Sheet.maxRows) - 1))
    }

    /// Puts rows of text at `cell`, keeping how the cells there are drawn.
    @discardableResult
    public mutating func paste(rows: [[String]], sheet index: Int, at cell: CellAddress) -> SheetRange {
        var end = cell
        for (r, row) in rows.enumerated() where cell.row + r < Sheet.maxRows {
            for (c, text) in row.enumerated() where cell.column + c < Sheet.maxColumns {
                let to = CellAddress(column: cell.column + c, row: cell.row + r)
                sheets[index][to].input = text
                end = CellAddress(column: max(end.column, to.column), row: max(end.row, to.row))
            }
        }
        return SheetRange(cell, end)
    }

    /// Cells whose words or values hold `text`, row by row.
    public func find(_ text: String, sheet index: Int) -> [CellAddress] {
        guard sheets.indices.contains(index), !text.isEmpty else { return [] }
        let calculator = SheetCalculator(self)
        return sheets[index].cells.keys.compactMap(CellAddress.init).filter { address in
            calculator.display(sheet: index, address).localizedStandardContains(text) || sheets[index][address].input.localizedStandardContains(text)
        }.sorted()
    }
}

extension SheetCalculator {
    /// Whether a cell holds or works out to a number.
    public func isNumber(sheet: Int, _ cell: CellAddress) -> Bool {
        if case .number = value(sheet: sheet, cell) { true } else { false }
    }

    public func summary(sheet: Int, _ range: SheetRange) -> SheetSummary {
        guard workbook.sheets.indices.contains(sheet) else { return SheetSummary() }
        var out = SheetSummary()
        // Whole columns are mostly empty: go by the cells there are when those are fewer.
        let cells = workbook.sheets[sheet].cells
        let chosen = cells.count < range.count ? cells.keys.compactMap(CellAddress.init).filter(range.contains) : range.cells
        for cell in chosen {
            let value = value(sheet: sheet, cell)
            if value != .empty { out.filled += 1 }
            guard case .number(let number) = value else { continue }
            out.low = out.numbers == 0 ? number : min(out.low, number)
            out.high = out.numbers == 0 ? number : max(out.high, number)
            out.numbers += 1
            out.sum += number
        }
        return out
    }

    /// A chart's labels and numbers. The first row names the lines when it has words over
    /// numbers, and the first column names the points when it isn't numbers. One row of
    /// numbers reads across.
    public func chartData(sheet: Int, _ range: SheetRange) -> SheetChartData {
        guard workbook.sheets.indices.contains(sheet), range.count <= 20_000 else { return SheetChartData(labels: [], series: []) }
        var grid = range.rows.map { row in
            range.columns.map { column -> (value: SheetValue, shown: String) in
                let cell = CellAddress(column: column, row: row)
                return (value(sheet: sheet, cell), display(sheet: sheet, cell))
            }
        }
        func number(_ value: SheetValue) -> Double? { if case .number(let number) = value { number } else { nil } }
        var hasHeader = workbook.hasHeader(sheet: sheet, range)
        var hasLabels = range.columns.count > 1 && !grid.dropFirst(hasHeader ? 1 : 0).contains { number($0[0].value) != nil }
        // Wider than tall, with few lines: the points go across.
        if grid.count - (hasHeader ? 1 : 0) < range.columns.count - (hasLabels ? 1 : 0), grid.count <= 4 {
            grid = grid[0].indices.map { column in grid.map { $0[column] } }
            (hasHeader, hasLabels) = (hasLabels, hasHeader)
        }
        // Blank rows at the end (a whole column chosen) don't count.
        while let last = grid.last, grid.count > 1, last.allSatisfy({ $0.value == .empty }) { grid.removeLast() }
        let body = grid.dropFirst(hasHeader ? 1 : 0)
        let first = hasLabels ? 1 : 0
        let labels = body.enumerated().map { hasLabels ? $1[0].shown : String($0 + 1) }
        let series = (first..<(grid.first?.count ?? 0)).compactMap { column -> SheetChartData.Series? in
            let values = body.map { number($0[column].value) }
            guard values.contains(where: { $0 != nil }) else { return nil }
            return .init(name: hasHeader ? grid[0][column].shown : "\(column - first + 1)", values: values)
        }
        return SheetChartData(labels: labels, series: series)
    }
}

// MARK: - Series and dates

/// How some typed cells go on: 1, 2 → 3; Monday → Tuesday; Week 1 → Week 2.
struct SheetSeries {
    private var next: (Int) -> String?

    /// The k-th value after the ones given, or nil when they just repeat.
    func value(_ k: Int) -> String? { next(k) }

    init(_ inputs: [String]) {
        next = { _ in nil }
        guard let last = inputs.last, !inputs.contains(where: { $0.isEmpty || $0.hasPrefix("=") }) else { return }
        let numbers = inputs.compactMap { SheetNumber.parse($0)?.value }
        if numbers.count == inputs.count {
            guard numbers.count > 1 else { return }
            let step = numbers[1] - numbers[0]
            guard zip(numbers, numbers.dropFirst()).allSatisfy({ abs($1 - $0 - step) < 1e-9 }) else { return }
            next = { SheetNumber.plain(numbers.last! + step * Double($0 + 1)) }
            return
        }
        let days = inputs.compactMap(SheetDate.parse)
        if days.count == inputs.count {
            let step = days.count > 1 ? days[days.count - 1] - days[days.count - 2] : 1
            next = { SheetDate.iso(days.last! + step * ($0 + 1)) }
            return
        }
        for words in Self.cycles {
            let places = inputs.compactMap { input in words.firstIndex { $0.compare(input, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame } }
            guard places.count == inputs.count else { continue }
            let step = places.count > 1 ? places[places.count - 1] - places[places.count - 2] : 1
            let isUpper = last.count > 1 && last == last.uppercased(), isCapital = last.first?.isUppercase == true
            next = { k in
                let count = words.count
                let word = words[(((places.last! + step * (k + 1)) % count) + count) % count]
                return isUpper ? word.uppercased() : isCapital ? word.prefix(1).uppercased() + word.dropFirst() : word
            }
            return
        }
        // Words ending in a number.
        let tails = inputs.map { input -> (String, Int)? in
            let digits = String(input.reversed().prefix { $0.isASCII && $0.isNumber }.reversed())
            return Int(digits).map { (String(input.dropLast(digits.count)), $0) }
        }
        if let end = tails.last ?? nil, tails.allSatisfy({ $0?.0 == end.0 }), end.1 < 1_000_000 {
            let step = tails.count > 1 ? end.1 - tails[tails.count - 2]!.1 : 1
            next = { end.0 + String(end.1 + step * ($0 + 1)) }
        }
    }

    private static let cycles = [
        "lunes martes miércoles jueves viernes sábado domingo", "lun mar mié jue vie sáb dom",
        "enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre",
        "ene feb mar abr may jun jul ago sep oct nov dic",
        "monday tuesday wednesday thursday friday saturday sunday", "mon tue wed thu fri sat sun",
        "january february march april may june july august september october november december",
        "jan feb mar apr may jun jul aug sep oct nov dec",
    ].map { $0.split(separator: " ").map(String.init) }
}

/// Days as whole numbers, counted as Excel does (1 is the first of January 1900), and as they
/// are typed.
public enum SheetDate {
    private static let epoch = days(year: 1899, month: 12, day: 30)

    /// "2026-12-21", or "21/12/2026" (the month first where people write it so).
    public static func parse(_ text: String) -> Int? {
        guard (6...10).contains(text.utf8.count), let mark = text.first(where: { !$0.isNumber }), "-/.".contains(mark) else { return nil }
        let parts = text.split(separator: mark, omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
        let n = parts.compactMap { Int($0) }
        if parts[0].count == 4 { return serial(year: n[0], month: n[1], day: n[2]) }
        guard mark != ".", parts[2].count == 4 || parts[2].count == 2 else { return nil }
        let year = parts[2].count == 2 ? 2000 + n[2] : n[2]
        let monthFirst = Locale.current.region?.identifier == "US"
        return monthFirst ? serial(year: year, month: n[0], day: n[1]) ?? serial(year: year, month: n[1], day: n[0])
            : serial(year: year, month: n[1], day: n[0])
    }

    static func day(_ value: SheetValue) -> Int? {
        if case .text(let text) = value { parse(text) } else { nil }
    }

    /// Nil for a day that isn't in the calendar, such as the 31st of April.
    static func serial(year: Int, month: Int, day: Int) -> Int? {
        guard (1...12).contains(month), (1...31).contains(day), (1...9999).contains(year) else { return nil }
        let count = days(year: year, month: month, day: day)
        return civil(count).month == month ? count - epoch : nil
    }

    public static func parts(_ serial: Int) -> (year: Int, month: Int, day: Int) { civil(serial + epoch) }

    public static func iso(_ serial: Int) -> String {
        let (year, month, day) = parts(serial)
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// "21 dic 2026".
    public static func shown(_ serial: Int, locale: Locale = .current) -> String {
        let date = Date(timeIntervalSince1970: Double(serial + epoch) * 86_400)
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)
        style.timeZone = .gmt
        return date.formatted(style)
    }

    // Days from 1970-01-01, after Howard Hinnant's calendar arithmetic.
    private static func days(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    private static func civil(_ days: Int) -> (year: Int, month: Int, day: Int) {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, doy - (153 * mp + 2) / 5 + 1)
    }
}
