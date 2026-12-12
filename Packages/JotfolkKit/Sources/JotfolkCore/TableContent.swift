import Foundation

/// The cells of a table block: plain text in rows and columns, with an optional header row
/// and header column. Every row always has the same number of cells.
public struct TableContent: Codable, Hashable, Sendable {
    public private(set) var rows: [[String]]
    public var hasHeaderRow: Bool
    public var hasHeaderColumn: Bool

    public static let maxRows = 200
    public static let maxColumns = 20

    public init(rows: [[String]], hasHeaderRow: Bool = true, hasHeaderColumn: Bool = false) {
        self.rows = rows
        self.hasHeaderRow = hasHeaderRow
        self.hasHeaderColumn = hasHeaderColumn
        normalize()
    }

    /// An empty table, three by three with a header row, like a new one in Notion.
    public static func empty(rows: Int = 3, columns: Int = 3) -> TableContent {
        TableContent(rows: Array(repeating: Array(repeating: "", count: columns), count: rows))
    }

    public var rowCount: Int { rows.count }
    public var columnCount: Int { rows.first?.count ?? 0 }

    public subscript(row: Int, column: Int) -> String {
        get {
            guard rows.indices.contains(row), rows[row].indices.contains(column) else { return "" }
            return rows[row][column]
        }
        set {
            guard rows.indices.contains(row), rows[row].indices.contains(column) else { return }
            rows[row][column] = newValue
        }
    }

    // MARK: - Rows and columns

    public mutating func insertRow(at index: Int) {
        guard rowCount < Self.maxRows else { return }
        rows.insert(Array(repeating: "", count: max(columnCount, 1)), at: min(max(index, 0), rowCount))
    }

    public mutating func insertColumn(at index: Int) {
        guard columnCount < Self.maxColumns else { return }
        let index = min(max(index, 0), columnCount)
        for row in rows.indices { rows[row].insert("", at: index) }
    }

    /// Removes a row. The last one stays, so the table never ends up without cells.
    public mutating func removeRow(at index: Int) {
        guard rowCount > 1, rows.indices.contains(index) else { return }
        rows.remove(at: index)
    }

    /// Removes a column. The last one stays.
    public mutating func removeColumn(at index: Int) {
        guard columnCount > 1, (0..<columnCount).contains(index) else { return }
        for row in rows.indices { rows[row].remove(at: index) }
    }

    public mutating func moveRow(from source: Int, to destination: Int) {
        guard rows.indices.contains(source), rows.indices.contains(destination), source != destination else { return }
        let row = rows.remove(at: source)
        rows.insert(row, at: destination)
    }

    public mutating func moveColumn(from source: Int, to destination: Int) {
        let columns = 0..<columnCount
        guard columns.contains(source), columns.contains(destination), source != destination else { return }
        for row in rows.indices {
            let cell = rows[row].remove(at: source)
            rows[row].insert(cell, at: destination)
        }
    }

    public var isEmpty: Bool {
        rows.allSatisfy { $0.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
    }

    // MARK: - Text forms

    /// The words in the table, a row per line, for search and previews.
    public var plainText: String {
        rows.map { $0.filter { !$0.isEmpty }.joined(separator: " · ") }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// The table as Markdown, for Jot to read.
    public var markdown: String {
        guard columnCount > 0 else { return "" }
        func line(_ cells: [String]) -> String {
            "| " + cells.map { $0.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ") }
                .joined(separator: " | ") + " |"
        }
        var lines = rows.map(line)
        if hasHeaderRow {
            lines.insert(line(Array(repeating: "---", count: columnCount)), at: min(1, lines.count))
        }
        return lines.joined(separator: "\n")
    }

    /// Reads a Markdown table (`| a | b |` lines, with or without a `---` line under the header).
    /// Returns `nil` for text that isn't one.
    public init?(markdown: String) {
        let lines = markdown.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty, lines.allSatisfy({ $0.hasPrefix("|") }) else { return nil }
        var rows: [[String]] = []
        var hasHeaderRow = false
        for (index, line) in lines.enumerated() {
            let cells = Self.cells(of: line)
            if index == 1, cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) {
                hasHeaderRow = true
                continue
            }
            rows.append(cells)
        }
        guard !rows.isEmpty else { return nil }
        self.init(rows: rows, hasHeaderRow: hasHeaderRow)
    }

    private static func cells(of line: String) -> [String] {
        var body = Substring(line)
        if body.hasPrefix("|") { body = body.dropFirst() }
        if body.hasSuffix("|") && !body.hasSuffix("\\|") { body = body.dropLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in body {
            if escaped {
                current.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    /// Pads short rows and trims to the limits, so every row has the same cells.
    private mutating func normalize() {
        if rows.isEmpty { rows = [[""]] }
        rows = Array(rows.prefix(Self.maxRows))
        let width = min(max(rows.map(\.count).max() ?? 1, 1), Self.maxColumns)
        rows = rows.map { row in
            let row = Array(row.prefix(width))
            return row + Array(repeating: "", count: width - row.count)
        }
    }
}
