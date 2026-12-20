import Foundation

// Spreadsheets: a page of sheets of cells, like Excel or Numbers. A workbook lives in the
// payload of a `.sheet` block, so it syncs, shares and keeps its history like any block.
// What a person types is kept as typed (a number, words, or a formula starting with "=");
// values are worked out from that each time (`SheetCalculator`), never stored.

/// A cell's place: its column and row, from 0. Written "A1" ("A" the first column, "1" the
/// first row), with "$" kept only for writing.
public struct CellAddress: Hashable, Comparable, Sendable, CustomStringConvertible {
    public var column: Int
    public var row: Int

    public init(column: Int, row: Int) {
        self.column = column
        self.row = row
    }

    /// "A1", "$B$12", "aa3".
    public init?(_ text: String) {
        var letters = ""
        var digits = ""
        for character in text.uppercased() where character != "$" {
            if character.isLetter, digits.isEmpty, character.isASCII {
                letters.append(character)
            } else if character.isNumber, !letters.isEmpty, character.isASCII {
                digits.append(character)
            } else {
                return nil
            }
        }
        guard !letters.isEmpty, letters.count <= 3, let row = Int(digits), row >= 1,
              let column = Self.columnIndex(letters) else { return nil }
        self.init(column: column, row: row - 1)
    }

    public var description: String { Self.columnName(column) + String(row + 1) }

    /// "A" for 0, "Z" for 25, "AA" for 26.
    public static func columnName(_ index: Int) -> String {
        var index = index
        var name = ""
        repeat {
            name = String(UnicodeScalar(UInt8(65 + index % 26))) + name
            index = index / 26 - 1
        } while index >= 0
        return name
    }

    public static func columnIndex(_ letters: String) -> Int? {
        var index = 0
        for scalar in letters.uppercased().unicodeScalars {
            guard (65...90).contains(scalar.value) else { return nil }
            index = index * 26 + Int(scalar.value - 64)
        }
        return index > 0 ? index - 1 : nil
    }

    public static func < (lhs: CellAddress, rhs: CellAddress) -> Bool {
        (lhs.row, lhs.column) < (rhs.row, rhs.column)
    }
}

/// What a person typed in a cell, and how it is drawn.
public struct SheetCell: Codable, Hashable, Sendable {
    public enum Align: String, Codable, Sendable { case left, center, right }
    public enum Format: String, Codable, Sendable, CaseIterable { case automatic, number, currency, percent }

    public var input: String
    public var bold: Bool
    public var italic: Bool
    public var align: Align?
    public var format: Format

    public init(input: String = "", bold: Bool = false, italic: Bool = false, align: Align? = nil, format: Format = .automatic) {
        self.input = input
        self.bold = bold
        self.italic = italic
        self.align = align
        self.format = format
    }

    /// Whether the cell holds nothing worth keeping.
    public var isBlank: Bool { input.isEmpty && !bold && !italic && align == nil && format == .automatic }

    enum CodingKeys: String, CodingKey { case input = "v", bold = "b", italic = "i", align = "a", format = "f" }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        input = try container.decodeIfPresent(String.self, forKey: .input) ?? ""
        bold = try container.decodeIfPresent(Bool.self, forKey: .bold) ?? false
        italic = try container.decodeIfPresent(Bool.self, forKey: .italic) ?? false
        align = try? container.decodeIfPresent(Align.self, forKey: .align)
        format = (try? container.decodeIfPresent(Format.self, forKey: .format)) ?? .automatic
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !input.isEmpty { try container.encode(input, forKey: .input) }
        if bold { try container.encode(true, forKey: .bold) }
        if italic { try container.encode(true, forKey: .italic) }
        try container.encodeIfPresent(align, forKey: .align)
        if format != .automatic { try container.encode(format, forKey: .format) }
    }
}

/// One sheet: its name, its cells by address ("A1"), how many rows and columns it shows, and
/// any column made wider or narrower.
public struct Sheet: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var cells: [String: SheetCell]
    public var rows: Int
    public var columns: Int
    /// Column widths in points, by column letter, where not the usual.
    public var widths: [String: Double]

    public static let defaultRows = 60
    public static let defaultColumns = 12
    public static let maxRows = 2000
    public static let maxColumns = 100

    public init(id: String = UUID().uuidString, name: String, cells: [String: SheetCell] = [:],
                rows: Int = Sheet.defaultRows, columns: Int = Sheet.defaultColumns, widths: [String: Double] = [:]) {
        self.id = id
        self.name = name
        self.cells = cells
        self.rows = rows
        self.columns = columns
        self.widths = widths
    }

    enum CodingKeys: String, CodingKey { case id, name, cells, rows, columns, widths }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Sheet"
        cells = try container.decodeIfPresent([String: SheetCell].self, forKey: .cells) ?? [:]
        rows = min(max(try container.decodeIfPresent(Int.self, forKey: .rows) ?? Self.defaultRows, 1), Self.maxRows)
        columns = min(max(try container.decodeIfPresent(Int.self, forKey: .columns) ?? Self.defaultColumns, 1), Self.maxColumns)
        widths = try container.decodeIfPresent([String: Double].self, forKey: .widths) ?? [:]
    }

    public subscript(address: CellAddress) -> SheetCell {
        get { cells[address.description] ?? SheetCell() }
        set {
            if newValue.isBlank { cells[address.description] = nil } else { cells[address.description] = newValue }
            rows = max(rows, min(address.row + 1, Self.maxRows))
            columns = max(columns, min(address.column + 1, Self.maxColumns))
        }
    }

    /// The last row and column that hold anything.
    public var usedExtent: CellAddress? {
        let addresses = cells.keys.compactMap(CellAddress.init)
        guard !addresses.isEmpty else { return nil }
        return CellAddress(column: addresses.map(\.column).max()!, row: addresses.map(\.row).max()!)
    }

    // MARK: Rows and columns

    /// Inserts empty rows before `row`, moving what's below down and this sheet's formulas
    /// that point there with them. `Workbook.insertRows` also moves other sheets' formulas.
    public mutating func insertRows(at row: Int, count: Int = 1) {
        move(rowsFrom: row, by: count)
        rows = min(rows + count, Self.maxRows)
    }

    public mutating func deleteRows(at row: Int, count: Int = 1) {
        move(rowsFrom: row, by: -count)
        rows = max(rows - count, 1)
    }

    public mutating func insertColumns(at column: Int, count: Int = 1) {
        move(columnsFrom: column, by: count)
        columns = min(columns + count, Self.maxColumns)
    }

    public mutating func deleteColumns(at column: Int, count: Int = 1) {
        move(columnsFrom: column, by: -count)
        columns = max(columns - count, 1)
    }

    private mutating func move(rowsFrom start: Int, by delta: Int) {
        var moved: [String: SheetCell] = [:]
        for (key, var cell) in cells {
            guard let address = CellAddress(key) else { continue }
            if delta < 0, address.row >= start, address.row < start - delta { continue }
            let row = address.row >= start ? address.row + delta : address.row
            cell.input = SheetFormula.shifted(cell.input, sheet: name, own: name, rowsFrom: start, by: delta)
            moved[CellAddress(column: address.column, row: row).description] = cell
        }
        cells = moved
    }

    private mutating func move(columnsFrom start: Int, by delta: Int) {
        var moved: [String: SheetCell] = [:]
        var movedWidths: [String: Double] = [:]
        for (key, var cell) in cells {
            guard let address = CellAddress(key) else { continue }
            if delta < 0, address.column >= start, address.column < start - delta { continue }
            let column = address.column >= start ? address.column + delta : address.column
            cell.input = SheetFormula.shifted(cell.input, sheet: name, own: name, columnsFrom: start, by: delta)
            moved[CellAddress(column: column, row: address.row).description] = cell
        }
        for (letters, width) in widths {
            guard let column = CellAddress.columnIndex(letters) else { continue }
            if delta < 0, column >= start, column < start - delta { continue }
            movedWidths[CellAddress.columnName(column >= start ? column + delta : column)] = width
        }
        cells = moved
        widths = movedWidths
    }
}

/// A spreadsheet's sheets, in their tab order.
public struct Workbook: Codable, Hashable, Sendable {
    public var sheets: [Sheet]

    public init(sheets: [Sheet]) {
        self.sheets = sheets.isEmpty ? [Sheet(name: "Sheet 1")] : sheets
    }

    /// A new workbook with one empty sheet.
    public static func blank(sheetName: String = "Sheet 1") -> Workbook {
        Workbook(sheets: [Sheet(name: sheetName)])
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let sheets = try container.decodeIfPresent([Sheet].self, forKey: .sheets) ?? []
        self.init(sheets: sheets)
    }

    enum CodingKeys: String, CodingKey { case sheets }

    public func index(ofSheetNamed name: String) -> Int? {
        sheets.firstIndex { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    // MARK: Rows and columns, with every sheet's formulas

    public mutating func insertRows(sheet index: Int, at row: Int, count: Int = 1) {
        guard sheets.indices.contains(index) else { return }
        sheets[index].insertRows(at: row, count: count)
        shiftOthers(than: index) { SheetFormula.shifted($0, sheet: $1, own: $2, rowsFrom: row, by: count) }
    }

    public mutating func deleteRows(sheet index: Int, at row: Int, count: Int = 1) {
        guard sheets.indices.contains(index) else { return }
        sheets[index].deleteRows(at: row, count: count)
        shiftOthers(than: index) { SheetFormula.shifted($0, sheet: $1, own: $2, rowsFrom: row, by: -count) }
    }

    public mutating func insertColumns(sheet index: Int, at column: Int, count: Int = 1) {
        guard sheets.indices.contains(index) else { return }
        sheets[index].insertColumns(at: column, count: count)
        shiftOthers(than: index) { SheetFormula.shifted($0, sheet: $1, own: $2, columnsFrom: column, by: count) }
    }

    public mutating func deleteColumns(sheet index: Int, at column: Int, count: Int = 1) {
        guard sheets.indices.contains(index) else { return }
        sheets[index].deleteColumns(at: column, count: count)
        shiftOthers(than: index) { SheetFormula.shifted($0, sheet: $1, own: $2, columnsFrom: column, by: -count) }
    }

    /// Moves the references other sheets make to the changed sheet.
    private mutating func shiftOthers(than index: Int, _ shift: (String, String, String) -> String) {
        let changed = sheets[index].name
        for i in sheets.indices where i != index {
            let own = sheets[i].name
            for (key, cell) in sheets[i].cells where cell.input.hasPrefix("=") {
                sheets[i].cells[key]?.input = shift(cell.input, changed, own)
            }
        }
    }

    /// A sheet name not taken yet: "Sheet 2", "Sheet 3"…
    public func freshSheetName(base: String) -> String {
        var number = sheets.count + 1
        while index(ofSheetNamed: "\(base) \(number)") != nil { number += 1 }
        return "\(base) \(number)"
    }

    /// Renames a sheet and the formulas in every sheet that name it.
    public mutating func renameSheet(at index: Int, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard sheets.indices.contains(index), !name.isEmpty, self.index(ofSheetNamed: name) == nil || self.index(ofSheetNamed: name) == index else { return }
        let old = sheets[index].name
        sheets[index].name = name
        for i in sheets.indices {
            for (key, cell) in sheets[i].cells where cell.input.hasPrefix("=") {
                sheets[i].cells[key]?.input = SheetFormula.renamingSheet(cell.input, from: old, to: name)
            }
        }
    }

    /// The workbook as Markdown tables, one per sheet, with values worked out, for Jot and
    /// agents to read, search and previews.
    public func markdown(maxRows: Int = 200) -> String {
        let calculator = SheetCalculator(self)
        return sheets.indices.map { index in
            let sheet = sheets[index]
            guard let extent = sheet.usedExtent else { return "## \(sheet.name)\n\n(empty)" }
            let header = "| | " + (0...extent.column).map { CellAddress.columnName($0) }.joined(separator: " | ") + " |"
            let line = "|---|" + String(repeating: "---|", count: extent.column + 1)
            let body = (0...min(extent.row, maxRows - 1)).map { row in
                "| \(row + 1) | " + (0...extent.column).map { column in
                    let address = CellAddress(column: column, row: row)
                    return calculator.display(sheet: index, address).replacingOccurrences(of: "|", with: "\\|")
                }.joined(separator: " | ") + " |"
            }
            return "## \(sheet.name)\n\n" + ([header, line] + body).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    /// A sheet's values as shown, row by row, up to its last used cell (`[]` if empty).
    public func shownValues(sheet index: Int, maxRows: Int = 200) -> [[String]] {
        guard sheets.indices.contains(index), let extent = sheets[index].usedExtent else { return [] }
        let calculator = SheetCalculator(self)
        return (0...min(extent.row, maxRows - 1)).map { row in
            (0...extent.column).map { calculator.display(sheet: index, CellAddress(column: $0, row: row)) }
        }
    }

    /// Every value in the workbook on one line each, for search.
    public var plainText: String {
        sheets.flatMap { sheet in
            sheet.cells
                .compactMap { key, cell in CellAddress(key).map { ($0, cell.input) } }
                .sorted { ($0.0.row, $0.0.column) < ($1.0.row, $1.0.column) }
                .map(\.1)
                .filter { !$0.isEmpty && !$0.hasPrefix("=") }
        }.joined(separator: "\n")
    }
}

// MARK: - Values

/// What a cell works out to.
public enum SheetValue: Equatable, Sendable {
    case empty
    case number(Double)
    case text(String)
    case bool(Bool)
    case error(SheetError)

    public var number: Double? {
        switch self {
        case .number(let value): value
        case .bool(let value): value ? 1 : 0
        case .empty: 0
        case .text(let text): SheetNumber.parse(text)?.value
        case .error: nil
        }
    }

    public var text: String {
        switch self {
        case .empty: ""
        case .number(let value): SheetNumber.plain(value)
        case .text(let text): text
        case .bool(let value): value ? "TRUE" : "FALSE"
        case .error(let error): error.rawValue
        }
    }

    public var isError: Bool { if case .error = self { true } else { false } }
}

public enum SheetError: String, Error, Sendable {
    case reference = "#REF!"
    case divide = "#DIV/0!"
    case name = "#NAME?"
    case value = "#VALUE!"
    case circular = "#CIRC!"
    case syntax = "#ERROR!"
    case notAvailable = "#N/A"
}

/// Numbers as people type them and as cells show them.
public enum SheetNumber {
    /// "12", "-3.5", "1,234.50", "$12", "12 €", "15%". Answers the number and the format it
    /// suggests.
    public static func parse(_ text: String) -> (value: Double, format: SheetCell.Format)? {
        var text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        var format = SheetCell.Format.automatic
        var scale = 1.0
        if text.hasSuffix("%") {
            text.removeLast()
            format = .percent
            scale = 0.01
        }
        for symbol in ["$", "€", "£", "US$"] where text.contains(symbol) {
            text = text.replacingOccurrences(of: symbol, with: "")
            format = .currency
        }
        text = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        guard !text.isEmpty, text.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" || $0 == "+" || $0 == "e" || $0 == "E" }),
              let value = Double(text) else { return nil }
        return (value * scale, format)
    }

    /// Up to ten significant digits, without trailing zeros: "3", "0.25", "1234.5".
    public static func plain(_ value: Double) -> String {
        guard value.isFinite else { return SheetError.value.rawValue }
        if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
        var text = String(format: "%.10g", value)
        if text.contains("e") { return text }
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text
    }

    /// The value drawn in its cell's format, in the person's locale.
    public static func formatted(_ value: Double, _ format: SheetCell.Format, locale: Locale = .current) -> String {
        switch format {
        case .automatic:
            return plain(value)
        case .number:
            return value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        case .currency:
            let code = locale.currency?.identifier ?? "USD"
            return value.formatted(.currency(code: code).locale(locale))
        case .percent:
            return value.formatted(.percent.precision(.fractionLength(0...2)).locale(locale))
        }
    }
}

// MARK: - Formulas

/// The words of a formula, for working it out and for moving its references.
enum SheetToken: Equatable {
    case number(Double)
    case string(String)
    /// A cell or a range, with the sheet it names, if any.
    case reference(sheet: String?, from: CellAddress, to: CellAddress?)
    case name(String)
    case op(String)
    case open, close, separator
}

public enum SheetFormula {
    struct Located {
        let token: SheetToken
        let range: Range<String.Index>
    }

    /// Splits a formula (without its "=") into tokens. Throws on a character it can't read.
    static func tokens(_ text: String) throws -> [Located] {
        var out: [Located] = []
        var i = text.startIndex
        func peek(_ offset: Int = 0) -> Character? {
            guard let index = text.index(i, offsetBy: offset, limitedBy: text.endIndex), index < text.endIndex else { return nil }
            return text[index]
        }
        while i < text.endIndex {
            let c = text[i]
            let start = i
            if c.isWhitespace {
                i = text.index(after: i)
                continue
            }
            if c == "\"" {
                var value = ""
                i = text.index(after: i)
                var closed = false
                while i < text.endIndex {
                    if text[i] == "\"" {
                        let next = text.index(after: i)
                        if next < text.endIndex, text[next] == "\"" {
                            value.append("\"")
                            i = text.index(after: next)
                            continue
                        }
                        i = next
                        closed = true
                        break
                    }
                    value.append(text[i])
                    i = text.index(after: i)
                }
                guard closed else { throw SheetError.syntax }
                out.append(Located(token: .string(value), range: start..<i))
                continue
            }
            if c.isNumber || (c == "." && (peek(1)?.isNumber ?? false)) {
                var number = ""
                while i < text.endIndex, text[i].isNumber || text[i] == "." {
                    number.append(text[i])
                    i = text.index(after: i)
                }
                if i < text.endIndex, text[i] == "e" || text[i] == "E" {
                    var exponent = "e"
                    var j = text.index(after: i)
                    if j < text.endIndex, text[j] == "-" || text[j] == "+" {
                        exponent.append(text[j])
                        j = text.index(after: j)
                    }
                    var digits = ""
                    while j < text.endIndex, text[j].isNumber {
                        digits.append(text[j])
                        j = text.index(after: j)
                    }
                    if !digits.isEmpty {
                        number += exponent + digits
                        i = j
                    }
                }
                guard let value = Double(number) else { throw SheetError.syntax }
                out.append(Located(token: .number(value), range: start..<i))
                continue
            }
            // 'Sheet name'!A1
            if c == "'" {
                var name = ""
                i = text.index(after: i)
                var closed = false
                while i < text.endIndex {
                    if text[i] == "'" {
                        let next = text.index(after: i)
                        if next < text.endIndex, text[next] == "'" {
                            name.append("'")
                            i = text.index(after: next)
                            continue
                        }
                        i = next
                        closed = true
                        break
                    }
                    name.append(text[i])
                    i = text.index(after: i)
                }
                guard closed, i < text.endIndex, text[i] == "!" else { throw SheetError.syntax }
                i = text.index(after: i)
                let (reference, end) = try readReference(text, from: i)
                guard case .reference(_, let from, let to) = reference else { throw SheetError.syntax }
                i = end
                out.append(Located(token: .reference(sheet: name, from: from, to: to), range: start..<i))
                continue
            }
            if c.isLetter || c == "$" || c == "_" {
                var word = ""
                var j = i
                while j < text.endIndex, text[j].isLetter || text[j].isNumber || text[j] == "$" || text[j] == "_" || text[j] == "." {
                    word.append(text[j])
                    j = text.index(after: j)
                }
                if j < text.endIndex, text[j] == "!" {
                    // Sheet!A1
                    let (reference, end) = try readReference(text, from: text.index(after: j))
                    guard case .reference(_, let from, let to) = reference else { throw SheetError.syntax }
                    i = end
                    out.append(Located(token: .reference(sheet: word, from: from, to: to), range: start..<i))
                    continue
                }
                if CellAddress(word) != nil, !(j < text.endIndex && text[j] == "(") {
                    let (reference, end) = try readReference(text, from: i)
                    i = end
                    out.append(Located(token: reference, range: start..<i))
                    continue
                }
                i = j
                out.append(Located(token: .name(word.uppercased()), range: start..<i))
                continue
            }
            switch c {
            case "(": out.append(Located(token: .open, range: start..<text.index(after: i)))
            case ")": out.append(Located(token: .close, range: start..<text.index(after: i)))
            case ",", ";": out.append(Located(token: .separator, range: start..<text.index(after: i)))
            case "<", ">":
                let next = peek(1)
                if next == "=" || (c == "<" && next == ">") {
                    let end = text.index(i, offsetBy: 2)
                    out.append(Located(token: .op(String(text[i..<end])), range: start..<end))
                    i = end
                    continue
                }
                out.append(Located(token: .op(String(c)), range: start..<text.index(after: i)))
            case "+", "-", "*", "/", "^", "&", "=", "%":
                out.append(Located(token: .op(String(c)), range: start..<text.index(after: i)))
            case "×": out.append(Located(token: .op("*"), range: start..<text.index(after: i)))
            case "÷": out.append(Located(token: .op("/"), range: start..<text.index(after: i)))
            case "−": out.append(Located(token: .op("-"), range: start..<text.index(after: i)))
            default: throw SheetError.syntax
            }
            i = text.index(after: i)
        }
        return out
    }

    /// A cell ("A1", "$A$1") or range ("A1:B5") starting at `start`.
    private static func readReference(_ text: String, from start: String.Index) throws -> (SheetToken, String.Index) {
        func address(at index: String.Index) -> (CellAddress, String.Index)? {
            var word = ""
            var j = index
            while j < text.endIndex, text[j].isLetter || text[j].isNumber || text[j] == "$" {
                word.append(text[j])
                j = text.index(after: j)
            }
            return CellAddress(word).map { ($0, j) }
        }
        guard let (from, end) = address(at: start) else { throw SheetError.reference }
        if end < text.endIndex, text[end] == ":", let (to, rangeEnd) = address(at: text.index(after: end)) {
            return (.reference(sheet: nil, from: from, to: to), rangeEnd)
        }
        return (.reference(sheet: nil, from: from, to: nil), end)
    }

    /// The formula with its references moved when rows or columns are inserted or deleted.
    /// `sheet` is the sheet the change happened in; references to it (or, without a sheet
    /// name, from a cell of `own`) move. A reference to a deleted cell becomes #REF!.
    public static func shifted(_ input: String, sheet: String?, own: String, rowsFrom: Int? = nil, columnsFrom: Int? = nil, by delta: Int) -> String {
        guard input.hasPrefix("=") else { return input }
        let body = String(input.dropFirst())
        guard let located = try? tokens(body) else { return input }
        var result = body
        for item in located.reversed() {
            guard case .reference(let name, let from, let to) = item.token else { continue }
            // Which sheet the reference points at: its own name, or the sheet the formula is in.
            let target = name ?? own
            guard target.compare(sheet ?? own, options: [.caseInsensitive]) == .orderedSame else { continue }
            func move(_ address: CellAddress) -> CellAddress? {
                var address = address
                if let start = rowsFrom, address.row >= start {
                    if delta < 0, address.row < start - delta { return nil }
                    address.row += delta
                }
                if let start = columnsFrom, address.column >= start {
                    if delta < 0, address.column < start - delta { return nil }
                    address.column += delta
                }
                return address
            }
            let original = String(body[item.range])
            let prefix = original.lastIndex(of: "!").map { String(original[...$0]) } ?? ""
            let replacement: String
            if let to {
                let low = CellAddress(column: min(from.column, to.column), row: min(from.row, to.row))
                let high = CellAddress(column: max(from.column, to.column), row: max(from.row, to.row))
                // A range keeps what's left of it when some of its cells are deleted.
                if let a = move(low) ?? clampStart(low, rowsFrom: rowsFrom, columnsFrom: columnsFrom),
                   let b = move(high) ?? clampEnd(high, rowsFrom: rowsFrom, columnsFrom: columnsFrom),
                   a.row <= b.row, a.column <= b.column {
                    replacement = prefix + "\(a):\(b)"
                } else {
                    replacement = SheetError.reference.rawValue
                }
            } else if let moved = move(from) {
                replacement = prefix + moved.description
            } else {
                replacement = SheetError.reference.rawValue
            }
            result.replaceSubrange(item.range, with: replacement)
        }
        return "=" + result
    }

    /// A range's start whose cell was deleted moves to the first cell after the deletion.
    private static func clampStart(_ address: CellAddress, rowsFrom: Int?, columnsFrom: Int?) -> CellAddress? {
        var address = address
        if let start = rowsFrom { address.row = start }
        if let start = columnsFrom { address.column = start }
        return address
    }

    /// A range's end whose cell was deleted moves to the last cell before the deletion.
    private static func clampEnd(_ address: CellAddress, rowsFrom: Int?, columnsFrom: Int?) -> CellAddress? {
        var address = address
        if let start = rowsFrom { address.row = start - 1 }
        if let start = columnsFrom { address.column = start - 1 }
        return address.row >= 0 && address.column >= 0 ? address : nil
    }

    /// The formula with a sheet's old name replaced by its new one.
    static func renamingSheet(_ input: String, from old: String, to new: String) -> String {
        guard input.hasPrefix("=") else { return input }
        let body = String(input.dropFirst())
        guard let located = try? tokens(body) else { return input }
        var result = body
        for item in located.reversed() {
            guard case .reference(let name?, let from, let to) = item.token,
                  name.compare(old, options: .caseInsensitive) == .orderedSame else { continue }
            result.replaceSubrange(item.range, with: quoted(new) + "!" + from.description + (to.map { ":\($0)" } ?? ""))
        }
        return "=" + result
    }

    /// A sheet's name as a formula writes it: quoted when it has spaces or symbols.
    public static func quoted(_ name: String) -> String {
        name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" } ? name : "'" + name.replacingOccurrences(of: "'", with: "''") + "'"
    }
}

/// Works out the cells of a workbook: each formula once, remembering what it found, and
/// #CIRC! for a formula that leads back to itself.
public final class SheetCalculator {
    public let workbook: Workbook
    private var values: [Key: SheetValue] = [:]
    private var visiting: Set<Key> = []
    private let today: Date

    private struct Key: Hashable {
        let sheet: Int
        let address: CellAddress
    }

    public init(_ workbook: Workbook, today: Date = .now) {
        self.workbook = workbook
        self.today = today
    }

    public func value(sheet: Int, _ address: CellAddress) -> SheetValue {
        let key = Key(sheet: sheet, address: address)
        if let known = values[key] { return known }
        guard workbook.sheets.indices.contains(sheet) else { return .error(.reference) }
        let cell = workbook.sheets[sheet][address]
        let input = cell.input
        let value: SheetValue
        if input.hasPrefix("="), input.count > 1 {
            if visiting.contains(key) { return .error(.circular) }
            visiting.insert(key)
            value = evaluate(String(input.dropFirst()), sheet: sheet)
            visiting.remove(key)
        } else if input.isEmpty {
            value = .empty
        } else if let number = SheetNumber.parse(input) {
            value = .number(number.value)
        } else if input.uppercased() == "TRUE" || input.uppercased() == "VERDADERO" {
            value = .bool(true)
        } else if input.uppercased() == "FALSE" || input.uppercased() == "FALSO" {
            value = .bool(false)
        } else {
            value = .text(input.hasPrefix("'") ? String(input.dropFirst()) : input)
        }
        values[key] = value
        return value
    }

    /// The format a cell is drawn in: its own, or the one its typed number suggests ("$12").
    /// A formula that only adds and subtracts takes the format of the first cell it uses, so
    /// a sum of prices reads as a price, as in Excel.
    public func format(sheet: Int, _ address: CellAddress) -> SheetCell.Format {
        format(sheet: sheet, address, depth: 0)
    }

    private func format(sheet: Int, _ address: CellAddress, depth: Int) -> SheetCell.Format {
        guard workbook.sheets.indices.contains(sheet) else { return .automatic }
        let cell = workbook.sheets[sheet][address]
        if cell.format != .automatic { return cell.format }
        guard cell.input.hasPrefix("="), depth < 8 else { return SheetNumber.parse(cell.input)?.format ?? .automatic }
        guard let tokens = try? SheetFormula.tokens(String(cell.input.dropFirst())).map(\.token) else { return .automatic }
        for token in tokens {
            switch token {
            case .op(let op) where ["*", "/", "^", "%", "×", "÷"].contains(op):
                return .automatic
            default:
                continue
            }
        }
        for token in tokens {
            guard case .reference(let name, let from, _) = token else { continue }
            let target = name.flatMap { workbook.index(ofSheetNamed: $0) } ?? (name == nil ? sheet : nil)
            guard let target else { return .automatic }
            return format(sheet: target, from, depth: depth + 1)
        }
        return .automatic
    }

    /// What the cell shows.
    public func display(sheet: Int, _ address: CellAddress, locale: Locale = .current) -> String {
        let value = value(sheet: sheet, address)
        if case .number(let number) = value {
            return SheetNumber.formatted(number, format(sheet: sheet, address), locale: locale)
        }
        if case .bool(let truth) = value {
            let spanish = locale.language.languageCode?.identifier == "es"
            return truth ? (spanish ? "VERDADERO" : "TRUE") : (spanish ? "FALSO" : "FALSE")
        }
        return value.text
    }

    // MARK: Working a formula out

    private func evaluate(_ formula: String, sheet: Int) -> SheetValue {
        do {
            let tokens = try SheetFormula.tokens(formula).map(\.token)
            var parser = Parser(tokens: tokens, calculator: self, sheet: sheet)
            let result = try parser.expression()
            guard parser.atEnd else { throw SheetError.syntax }
            return result.single
        } catch let error as SheetError {
            return .error(error)
        } catch {
            return .error(.syntax)
        }
    }

    /// A value, or the cells of a range, row by row.
    enum Operand {
        case value(SheetValue)
        case range([[SheetValue]])

        var single: SheetValue {
            switch self {
            case .value(let value): value
            case .range(let rows): rows.count == 1 && rows[0].count == 1 ? rows[0][0] : .error(.value)
            }
        }

        var flat: [SheetValue] {
            switch self {
            case .value(let value): [value]
            case .range(let rows): rows.flatMap { $0 }
            }
        }
    }

    fileprivate func resolve(sheet name: String?, from: CellAddress, to: CellAddress?, in sheet: Int) throws -> Operand {
        var index = sheet
        if let name {
            guard let found = workbook.index(ofSheetNamed: name) else { throw SheetError.reference }
            index = found
        }
        guard let to else { return .value(value(sheet: index, from)) }
        let rows = min(from.row, to.row)...max(from.row, to.row)
        let columns = min(from.column, to.column)...max(from.column, to.column)
        guard rows.count * columns.count <= 100_000 else { throw SheetError.reference }
        return .range(rows.map { row in columns.map { column in value(sheet: index, CellAddress(column: column, row: row)) } })
    }

    fileprivate var todayText: SheetValue {
        .text(today.formatted(.iso8601.year().month().day()))
    }
}

/// Reads a formula's tokens by precedence: comparison, then &, then + and -, then * and /,
/// then ^, then signs and %, then values, references, ( ) and functions.
private struct Parser {
    let tokens: [SheetToken]
    let calculator: SheetCalculator
    let sheet: Int
    var position = 0

    var atEnd: Bool { position >= tokens.count }

    private var current: SheetToken? { position < tokens.count ? tokens[position] : nil }

    private mutating func take(_ op: String) -> Bool {
        if case .op(op) = current {
            position += 1
            return true
        }
        return false
    }

    mutating func expression() throws -> SheetCalculator.Operand {
        var left = try concatenation()
        while case .op(let op) = current, ["=", "<>", "<", ">", "<=", ">="].contains(op) {
            position += 1
            let right = try concatenation()
            left = .value(compare(left.single, right.single, op))
        }
        return left
    }

    private mutating func concatenation() throws -> SheetCalculator.Operand {
        var left = try additive()
        while take("&") {
            let right = try additive()
            let a = left.single, b = right.single
            if case .error = a { return .value(a) }
            if case .error = b { return .value(b) }
            left = .value(.text(a.text + b.text))
        }
        return left
    }

    private mutating func additive() throws -> SheetCalculator.Operand {
        var left = try multiplicative()
        while case .op(let op) = current, op == "+" || op == "-" {
            position += 1
            let right = try multiplicative()
            left = .value(arithmetic(left.single, right.single) { op == "+" ? $0 + $1 : $0 - $1 })
        }
        return left
    }

    private mutating func multiplicative() throws -> SheetCalculator.Operand {
        var left = try power()
        while case .op(let op) = current, op == "*" || op == "/" {
            position += 1
            let right = try power()
            if op == "/", right.single.number == 0, !right.single.isError, !left.single.isError {
                left = .value(.error(.divide))
            } else {
                left = .value(arithmetic(left.single, right.single) { op == "*" ? $0 * $1 : $0 / $1 })
            }
        }
        return left
    }

    private mutating func power() throws -> SheetCalculator.Operand {
        let base = try unary()
        if take("^") {
            let exponent = try power()
            return .value(arithmetic(base.single, exponent.single) { pow($0, $1) })
        }
        return base
    }

    private mutating func unary() throws -> SheetCalculator.Operand {
        if take("-") { return .value(arithmetic(.number(0), try unary().single, -)) }
        if take("+") { return try unary() }
        var value = try primary()
        while take("%") { value = .value(arithmetic(value.single, .number(100), /)) }
        return value
    }

    private mutating func primary() throws -> SheetCalculator.Operand {
        guard let token = current else { throw SheetError.syntax }
        position += 1
        switch token {
        case .number(let value): return .value(.number(value))
        case .string(let text): return .value(.text(text))
        case .reference(let name, let from, let to): return try calculator.resolve(sheet: name, from: from, to: to, in: sheet)
        case .open:
            let inner = try expression()
            guard case .close = current else { throw SheetError.syntax }
            position += 1
            return inner
        case .name(let name):
            if case .open = current {
                position += 1
                var arguments: [SheetCalculator.Operand] = []
                if case .close = current {
                    position += 1
                } else {
                    while true {
                        arguments.append(try expression())
                        if case .separator = current { position += 1; continue }
                        guard case .close = current else { throw SheetError.syntax }
                        position += 1
                        break
                    }
                }
                return try SheetFunctions.call(name, arguments, calculator: calculator)
            }
            switch name {
            case "TRUE", "VERDADERO": return .value(.bool(true))
            case "FALSE", "FALSO": return .value(.bool(false))
            default: throw SheetError.name
            }
        default:
            throw SheetError.syntax
        }
    }

    private func arithmetic(_ a: SheetValue, _ b: SheetValue, _ operation: (Double, Double) -> Double) -> SheetValue {
        if case .error = a { return a }
        if case .error = b { return b }
        guard let x = a.number, let y = b.number else { return .error(.value) }
        let result = operation(x, y)
        return result.isFinite ? .number(result) : .error(.divide)
    }

    private func compare(_ a: SheetValue, _ b: SheetValue, _ op: String) -> SheetValue {
        if case .error = a { return a }
        if case .error = b { return b }
        let order: ComparisonResult
        if let x = SheetFunctions.numeric(a), let y = SheetFunctions.numeric(b) {
            order = x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame)
        } else {
            order = a.text.compare(b.text, options: [.caseInsensitive, .diacriticInsensitive])
        }
        switch op {
        case "=": return .bool(order == .orderedSame)
        case "<>": return .bool(order != .orderedSame)
        case "<": return .bool(order == .orderedAscending)
        case ">": return .bool(order == .orderedDescending)
        case "<=": return .bool(order != .orderedDescending)
        default: return .bool(order != .orderedAscending)
        }
    }
}

/// The functions formulas can call, by their English and Spanish names.
enum SheetFunctions {
    /// Every name a formula can call, for suggestions as it's typed.
    static let names: [String] = [
        "SUM", "AVERAGE", "MIN", "MAX", "COUNT", "COUNTA", "IF", "IFERROR", "AND", "OR", "NOT", "ROUND", "ABS", "SQRT",
        "POWER", "MOD", "INT", "PRODUCT", "MEDIAN", "SUMIF", "COUNTIF", "AVERAGEIF", "CONCAT", "LEN", "UPPER", "LOWER", "TRIM",
        "LEFT", "RIGHT", "TODAY",
    ]

    private static let aliases: [String: String] = [
        "SUMA": "SUM", "PROMEDIO": "AVERAGE", "CONTAR": "COUNT", "CONTARA": "COUNTA", "SI": "IF", "SI.ERROR": "IFERROR",
        "Y": "AND", "O": "OR", "NO": "NOT", "REDONDEAR": "ROUND", "RAIZ": "SQRT", "RAÍZ": "SQRT", "POTENCIA": "POWER",
        "RESIDUO": "MOD", "ENTERO": "INT", "PRODUCTO": "PRODUCT", "MEDIANA": "MEDIAN", "SUMAR.SI": "SUMIF",
        "CONTAR.SI": "COUNTIF", "PROMEDIO.SI": "AVERAGEIF", "CONCATENAR": "CONCAT", "LARGO": "LEN", "MAYUSC": "UPPER",
        "MINUSC": "LOWER", "ESPACIOS": "TRIM", "IZQUIERDA": "LEFT", "DERECHA": "RIGHT", "HOY": "TODAY", "CONCATENATE": "CONCAT",
    ]

    /// A value as a number when it is one (typed numbers and results, not words).
    static func numeric(_ value: SheetValue) -> Double? {
        switch value {
        case .number(let number): number
        case .bool(let truth): truth ? 1 : 0
        case .text(let text): SheetNumber.parse(text)?.value
        default: nil
        }
    }

    static func call(_ rawName: String, _ args: [SheetCalculator.Operand], calculator: SheetCalculator) throws -> SheetCalculator.Operand {
        let name = aliases[rawName] ?? rawName
        func need(_ range: ClosedRange<Int>) throws {
            guard range.contains(args.count) else { throw SheetError.value }
        }
        /// The numbers among the arguments: every number in a range, and single arguments
        /// read as numbers. An error anywhere is the answer.
        func numbers() throws -> [Double] {
            var out: [Double] = []
            for arg in args {
                switch arg {
                case .range(let rows):
                    for value in rows.flatMap({ $0 }) {
                        if case .error(let error) = value { throw error }
                        if case .number(let number) = value { out.append(number) }
                    }
                case .value(let value):
                    if case .error(let error) = value { throw error }
                    if case .empty = value { continue }
                    guard let number = value.number else { throw SheetError.value }
                    out.append(number)
                }
            }
            return out
        }
        func number(_ index: Int) throws -> Double {
            let value = args[index].single
            if case .error(let error) = value { throw error }
            guard let number = value.number else { throw SheetError.value }
            return number
        }
        func text(_ index: Int) throws -> String {
            let value = args[index].single
            if case .error(let error) = value { throw error }
            return value.text
        }
        func truth(_ value: SheetValue) throws -> Bool {
            switch value {
            case .error(let error): throw error
            case .bool(let truth): return truth
            case .empty: return false
            case .number(let number): return number != 0
            case .text(let text):
                switch text.uppercased() {
                case "TRUE", "VERDADERO": return true
                case "FALSE", "FALSO", "": return false
                default: throw SheetError.value
                }
            }
        }
        func result(_ value: Double) -> SheetCalculator.Operand {
            .value(value.isFinite ? .number(value) : .error(.value))
        }

        switch name {
        case "SUM": return result(try numbers().reduce(0, +))
        case "PRODUCT": return result(try numbers().reduce(1, *))
        case "AVERAGE":
            let values = try numbers()
            guard !values.isEmpty else { return .value(.error(.divide)) }
            return result(values.reduce(0, +) / Double(values.count))
        case "MIN": return result(try numbers().min() ?? 0)
        case "MAX": return result(try numbers().max() ?? 0)
        case "MEDIAN":
            let values = try numbers().sorted()
            guard !values.isEmpty else { return .value(.error(.value)) }
            let middle = values.count / 2
            return result(values.count % 2 == 0 ? (values[middle - 1] + values[middle]) / 2 : values[middle])
        case "COUNT":
            return result(Double(args.flatMap(\.flat).filter { if case .number = $0 { true } else { false } }.count))
        case "COUNTA":
            return result(Double(args.flatMap(\.flat).filter { $0 != .empty }.count))
        case "IF":
            try need(2...3)
            if try truth(args[0].single) { return args[1] }
            return args.count == 3 ? args[2] : .value(.bool(false))
        case "IFERROR":
            try need(2...2)
            return args[0].single.isError ? args[1] : args[0]
        case "AND":
            return .value(.bool(try args.flatMap(\.flat).filter { $0 != .empty }.allSatisfy { try truth($0) }))
        case "OR":
            return .value(.bool(try args.flatMap(\.flat).contains { try truth($0) }))
        case "NOT":
            try need(1...1)
            return .value(.bool(!(try truth(args[0].single))))
        case "ROUND":
            try need(1...2)
            let places = args.count == 2 ? try number(1) : 0
            let scale = pow(10, places.rounded())
            return result((try number(0) * scale).rounded() / scale)
        case "ABS": try need(1...1); return result(abs(try number(0)))
        case "SQRT":
            try need(1...1)
            let value = try number(0)
            guard value >= 0 else { return .value(.error(.value)) }
            return result(value.squareRoot())
        case "POWER": try need(2...2); return result(pow(try number(0), try number(1)))
        case "MOD":
            try need(2...2)
            let divisor = try number(1)
            guard divisor != 0 else { return .value(.error(.divide)) }
            let value = try number(0)
            return result(value - divisor * (value / divisor).rounded(.down))
        case "INT": try need(1...1); return result((try number(0)).rounded(.down))
        case "SUMIF", "COUNTIF", "AVERAGEIF":
            try need(name == "COUNTIF" ? 2...2 : 2...3)
            guard case .range(let rows) = args[0] else { throw SheetError.value }
            let tested = rows.flatMap { $0 }
            let summed: [SheetValue]
            if args.count == 3, case .range(let sumRows) = args[2] { summed = sumRows.flatMap { $0 } } else { summed = tested }
            let criterion = args[1].single
            let matching = tested.indices.filter { matches(tested[$0], criterion) }
            if name == "COUNTIF" { return result(Double(matching.count)) }
            let values = matching.compactMap { $0 < summed.count ? numeric(summed[$0]) : nil }
            if name == "SUMIF" { return result(values.reduce(0, +)) }
            guard !values.isEmpty else { return .value(.error(.divide)) }
            return result(values.reduce(0, +) / Double(values.count))
        case "CONCAT":
            var out = ""
            for value in args.flatMap(\.flat) {
                if case .error = value { return .value(value) }
                out += value.text
            }
            return .value(.text(out))
        case "LEN": try need(1...1); return result(Double(try text(0).count))
        case "UPPER": try need(1...1); return .value(.text(try text(0).uppercased()))
        case "LOWER": try need(1...1); return .value(.text(try text(0).lowercased()))
        case "TRIM":
            try need(1...1)
            return .value(.text(try text(0).split(whereSeparator: \.isWhitespace).joined(separator: " ")))
        case "LEFT", "RIGHT":
            try need(1...2)
            let words = try text(0)
            let count = max(0, Int(args.count == 2 ? try number(1) : 1))
            return .value(.text(String(name == "LEFT" ? words.prefix(count) : words.suffix(count))))
        case "TODAY":
            return .value(calculator.todayText)
        default:
            throw SheetError.name
        }
    }

    /// Whether a value meets a criterion like 5, "Comida", ">100" or "<>x".
    static func matches(_ value: SheetValue, _ criterion: SheetValue) -> Bool {
        var text = criterion.text
        var op = "="
        for candidate in ["<>", ">=", "<=", ">", "<", "="] where text.hasPrefix(candidate) {
            op = candidate
            text = String(text.dropFirst(candidate.count))
            break
        }
        if let target = SheetNumber.parse(text)?.value, let number = numeric(value) {
            switch op {
            case ">": return number > target
            case "<": return number < target
            case ">=": return number >= target
            case "<=": return number <= target
            case "<>": return number != target
            default: return number == target
            }
        }
        let same = value.text.compare(text, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        return op == "<>" ? !same : (op == "=" && same)
    }
}
