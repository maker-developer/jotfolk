import Foundation

// Code that runs in a note: what it's given, what it answers, and what the note keeps of it.
// It runs on the device, with no network (see `CodeSandbox` in the app and `CodeSQL`).

/// A value in and out of running code.
public enum RunValue: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case text(String)

    public init(from decoder: any Decoder) throws {
        let box = try decoder.singleValueContainer()
        if box.decodeNil() { self = .null }
        else if let value = try? box.decode(Bool.self) { self = .bool(value) }
        else if let value = try? box.decode(Double.self) { self = .number(value) }
        else { self = .text(try box.decode(String.self)) }
    }

    public func encode(to encoder: any Encoder) throws {
        var box = encoder.singleValueContainer()
        switch self {
        case .null: try box.encodeNil()
        case .bool(let value): try box.encode(value)
        case .number(let value): if value.isFinite { try box.encode(value) } else { try box.encodeNil() }
        case .text(let value): try box.encode(value)
        }
    }

    public init(_ value: SheetValue) {
        switch value {
        case .empty, .error: self = .null
        case .number(let number): self = .number(number)
        case .bool(let flag): self = .bool(flag)
        case .text(let text): self = .text(text)
        }
    }

    public var number: Double? { if case .number(let value) = self { value } else { nil } }

    /// As people read it: thousands apart, two decimals at most.
    public func shown(locale: Locale = .current) -> String {
        switch self {
        case .null: ""
        case .bool(let value): value ? "✓" : "–"
        case .number(let value): value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        case .text(let text): text
        }
    }
}

/// One thing the code showed.
public struct CodeOutput: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case text, error, metric, table, chart }

    public struct Series: Codable, Hashable, Sendable {
        public var name: String
        public var values: [Double?]
        public init(name: String, values: [Double?]) { self.name = name; self.values = values }
    }

    public var kind: Kind
    public var title: String?
    public var text: String?
    /// The line of an error, from 1.
    public var line: Int?
    public var value: RunValue?
    public var columns: [String]?
    public var rows: [[RunValue]]?
    /// Rows left out of a long table.
    public var more: Int?
    public var chart: SheetChart.Kind?
    public var labels: [String]?
    public var series: [Series]?

    public init(kind: Kind, title: String? = nil, text: String? = nil, line: Int? = nil, columns: [String]? = nil, rows: [[RunValue]]? = nil, more: Int? = nil) {
        self.kind = kind
        self.title = title
        self.text = text
        self.line = line
        self.columns = columns
        self.rows = rows
        self.more = more
    }

    public static let maxRows = 200
    public static let maxOutputs = 40

    /// A table as a spreadsheet, to go on working with.
    public func sheet(named name: String) -> Sheet? {
        guard kind == .table, let columns, let rows else { return nil }
        var sheet = Sheet(name: name)
        for (index, column) in columns.enumerated() {
            sheet[CellAddress(column: index, row: 0)] = SheetCell(input: column, bold: true)
        }
        for (row, values) in rows.enumerated() {
            for (column, value) in values.enumerated() {
                let input: String = switch value {
                case .null: ""
                case .bool(let flag): flag ? "TRUE" : "FALSE"
                case .number(let number): SheetNumber.plain(number)
                // Words that start like a formula stay words.
                case .text(let text): text.hasPrefix("=") ? " " + text : text
                }
                if !input.isEmpty { sheet[CellAddress(column: column, row: row + 1)] = SheetCell(input: input) }
            }
        }
        return sheet
    }
}

/// Something the code asks for: a control over the result, which runs it again when it changes.
public struct CodeInput: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case number, text, choice, toggle }
    public var name: String
    public var kind: Kind
    public var value: RunValue
    public var options: [String]?
    public var min: Double?
    public var max: Double?
    public var step: Double?
    public var id: String { name }
}

/// What a run gave.
public struct CodeResult: Codable, Hashable, Sendable {
    public var outputs: [CodeOutput]
    public var inputs: [CodeInput]
    public var at: Date

    public init(outputs: [CodeOutput], inputs: [CodeInput] = [], at: Date = .now) {
        self.outputs = outputs
        self.inputs = inputs
        self.at = at
    }

    public var failed: Bool { outputs.contains { $0.kind == .error } }
}

/// What a code block keeps about running: the data and answers chosen, and its last result, so
/// a note opens with it already there. Nothing runs until someone asks.
public struct CodeRunState: Codable, Hashable, Sendable {
    /// The ready-made function it came from, whose code starts hidden.
    public var recipe: String?
    /// The data `data()` reads.
    public var source: String?
    public var inputs: [String: RunValue] = [:]
    public var showsCode: Bool?
    public var result: CodeResult?

    public init(recipe: String? = nil, source: String? = nil) {
        self.recipe = recipe
        self.source = source
    }
}

extension CodeLanguage {
    /// Whether the device runs it.
    public var runs: Bool { self == .javascript || self == .python || self == .sql }
}

/// What code is given to run with.
public struct CodeJob: Codable, Sendable {
    public struct Table: Codable, Sendable {
        public var columns: [String]
        public var rows: [[RunValue]]
        public init(_ table: SheetTable) {
            columns = CodeTables.distinct(table.columns)
            rows = table.rows.map { $0.map(RunValue.init) }
        }
    }

    public var code: String
    /// Only the data the code names.
    public var tables: [String: Table]
    /// The names of all there is, for when the code asks for one that isn't there.
    public var names: [String]
    public var source: String?
    public var inputs: [String: RunValue]
    public var spanish: Bool
    /// The day it runs, "2026-12-21".
    public var today: String

    public init(code: String, tables: [String: SheetTable], names: [String], source: String?, inputs: [String: RunValue], spanish: Bool, today: String) {
        self.code = code
        self.tables = tables.mapValues(Table.init)
        self.names = names
        self.source = source
        self.inputs = inputs
        self.spanish = spanish
        self.today = today
    }
}

public enum CodeTables {
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }

    /// The names the code mentions: only that data is handed to it.
    public static func mentioned(in code: String, of names: [String]) -> [String] {
        let code = fold(code)
        return names.filter { !$0.isEmpty && code.contains(fold($0)) }
    }

    /// Whether the code reads the block's chosen data, `data()`, rather than one by its name.
    public static func readsChosen(_ code: String, language: CodeLanguage) -> Bool {
        let pattern = language == .sql ? #"(?i)\b(from|join)\s+"?(data|datos)\b"# : #"\b(data|datos|df|column|columna)\s*\("#
        return code.range(of: pattern, options: .regularExpression) != nil
    }

    /// Column names, none blank and none twice.
    static func distinct(_ names: [String]) -> [String] {
        var seen: Set<String> = []
        return names.enumerated().map { index, name in
            let base = name.trimmingCharacters(in: .whitespacesAndNewlines)
            var name = base.isEmpty ? "Col \(index + 1)" : base
            var next = 2
            while !seen.insert(name.lowercased()).inserted { name = "\(base.isEmpty ? "Col" : base) \(next)"; next += 1 }
            return name
        }
    }

    /// The table a sheet holds: its first row of names, and the rows under it down to a blank
    /// one. A closing row of totals isn't data, and is left out so sums don't count it twice.
    public static func table(in workbook: Workbook, sheet index: Int) -> SheetTable? {
        guard workbook.sheets.indices.contains(index), let end = workbook.sheets[index].usedExtent else { return nil }
        let calculator = SheetCalculator(workbook)
        func value(_ column: Int, _ row: Int) -> SheetValue {
            let address = CellAddress(column: column, row: row)
            let value = calculator.value(sheet: index, address)
            switch value {
            case .number(let number) where calculator.format(sheet: index, address) == .date && abs(number) < 3_000_000:
                return .text(SheetDate.iso(Int(number.rounded(.down))))
            case .text(let text):
                return SheetDate.parse(text).map { .text(SheetDate.iso($0)) } ?? (text.isEmpty ? .empty : value)
            default: return value
            }
        }
        for row in 0...min(end.row, 40) {
            guard let first = (0...end.column).first(where: { value($0, row) != .empty }) else { continue }
            var last = first
            while last < end.column, value(last + 1, row) != .empty { last += 1 }
            let names = (first...last).map { value($0, row) }
            // Names are words, and there's something under them.
            guard names.allSatisfy({ if case .text = $0 { true } else { false } }), row < end.row,
                  (first...last).contains(where: { value($0, row + 1) != .empty }), last > first || end.column == first else { continue }
            var rows: [[SheetValue]] = []
            var next = row + 1
            while next <= end.row {
                let cells = (first...last).map { value($0, next) }
                if cells.allSatisfy({ $0 == .empty }) { break }
                rows.append(cells)
                next += 1
            }
            if rows.count > 1, case .text(let word)? = rows.last?.first(where: { $0 != .empty }), ["total", "totals", "totales", "suma"].contains(fold(word)) { rows.removeLast() }
            return SheetTable(columns: names.map(\.text), rows: rows)
        }
        return nil
    }

    /// A table block, its numbers and days read as such.
    public static func table(_ content: TableContent) -> SheetTable? {
        guard content.rowCount > 1 else { return nil }
        let rows = content.rows.dropFirst().map { row in
            row.map { cell -> SheetValue in
                let text = cell.trimmingCharacters(in: .whitespaces)
                if text.isEmpty { return .empty }
                if let day = SheetDate.parse(text) { return .text(SheetDate.iso(day)) }
                return SheetNumber.parse(text).map { .number($0.value) } ?? .text(text)
            }
        }.filter { !$0.allSatisfy { $0 == .empty } }
        return SheetTable(columns: content.rows[0], rows: rows)
    }

    /// Half a year of made-up expenses, to try things with.
    public static func example(spanish: Bool, today: Date = .now, calendar: Calendar = .current) -> SheetTable {
        let kinds: [(String, String, [Double])] = [
            ("Food", "Comida", [212, 238, 225, 251, 240, 268]), ("Home", "Casa", [540, 540, 540, 565, 565, 565]),
            ("Transport", "Transporte", [62, 48, 71, 55, 66, 59]), ("Leisure", "Ocio", [84, 120, 65, 98, 140, 175]),
        ]
        var rows: [[SheetValue]] = []
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: today)) ?? today
        for month in 0..<6 {
            let first = calendar.date(byAdding: .month, value: month - 6, to: start) ?? start
            for (index, kind) in kinds.enumerated() {
                let day = calendar.date(byAdding: .day, value: 3 + index * 6, to: first) ?? first
                let parts = calendar.dateComponents([.year, .month, .day], from: day)
                rows.append([.text(String(format: "%04d-%02d-%02d", parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)),
                             .text(spanish ? kind.1 : kind.0), .number(kind.2[month])])
            }
        }
        return SheetTable(columns: spanish ? ["Fecha", "Tipo", "Importe"] : ["Date", "Kind", "Amount"], rows: rows)
    }
}
