import Foundation
import SwiftData
import JotfolkCore

// Jot and spreadsheets: it reads what cells show and the formulas behind them, makes new ones,
// writes cells and lays charts over them. Everything it writes in one spreadsheet during an
// answer is one card, whose Undo puts the cells back as they were.

extension AssistantTools {
    /// The icon a spreadsheet page wears, which gives it its face.
    nonisolated static let sheetIcon = "spreadsheet"

    // MARK: Finding

    struct SheetSpot {
        var page: Page
        var block: Block
        var book: Workbook
        var index: Int
        var sheet: Sheet { book.sheets[index] }
    }

    /// The spreadsheet block a call means: in the page it names or the open one, the one with a
    /// sheet of that name, else the first.
    func sheetBlock(_ args: JSONValue) -> (page: Page, block: Block)? {
        let reference = args["page"]?.stringValue ?? ""
        guard let page = reference.isEmpty ? openPage : findPage(reference) else { return nil }
        let blocks = page.orderedBlocks.filter { $0.type == .sheet }
        let name = args["sheet"]?.stringValue ?? ""
        let named = name.isEmpty ? nil : blocks.first { $0.workbook.index(ofSheetNamed: name) != nil }
        return (named ?? blocks.first).map { (page, $0) }
    }

    private func sheetSpot(_ args: JSONValue) throws -> SheetSpot {
        let reference = args["page"]?.stringValue ?? ""
        guard let page = reference.isEmpty ? openPage : findPage(reference) else {
            throw ToolFailure(reference.isEmpty ? "No page is open; pass a page id." : "No page matches that id or title.")
        }
        guard let (_, block) = sheetBlock(args) else { throw ToolFailure("“\(page.title)” has no spreadsheet. make_spreadsheet makes one.") }
        let book = block.workbook
        let name = args["sheet"]?.stringValue ?? ""
        guard let index = name.isEmpty ? 0 : book.index(ofSheetNamed: name) else {
            throw ToolFailure("No sheet “\(name)”. Its sheets: \(book.sheets.map(\.name).joined(separator: ", ")).")
        }
        return SheetSpot(page: page, block: block, book: book, index: index)
    }

    private func sheetRange(_ text: String) throws -> SheetRange {
        guard let range = SheetRange(text), range.high.row < Sheet.maxRows, range.high.column < Sheet.maxColumns else {
            throw ToolFailure("“\(text)” isn't a range of cells. Write it like A1:C9.")
        }
        return range
    }

    // MARK: Reading

    /// Cells as lines, a row each: "B9: 42 (=SUM(B2:B8))". Blank cells are left out.
    private func cellLines(_ book: Workbook, sheet index: Int, in range: SheetRange) -> [String] {
        let calculator = SheetCalculator(book, today: now)
        return range.rows.compactMap { row in
            let cells = range.columns.compactMap { column -> String? in
                let address = CellAddress(column: column, row: row)
                let input = book.sheets[index][address].input
                guard !input.isEmpty else { return nil }
                let shown = "\(address): \(calculator.display(sheet: index, address))"
                return input.hasPrefix("=") ? "\(shown) (\(input))" : shown
            }
            return cells.isEmpty ? nil : cells.joined(separator: " | ")
        }
    }

    /// Formulas anywhere in the workbook that don't work out: "Summary!B4: #NAME?".
    private func sheetErrors(_ book: Workbook) -> [String] {
        let calculator = SheetCalculator(book, today: now)
        return book.sheets.indices.flatMap { index in
            book.sheets[index].cells
                .filter { $0.value.input.hasPrefix("=") }
                .keys.compactMap(CellAddress.init).sorted()
                .filter { calculator.value(sheet: index, $0).isError }
                .map { "\(book.sheets[index].name)!\($0): \(calculator.value(sheet: index, $0).text)" }
        }
    }

    /// Totals that leave out the number just before them, said so the model looks again: it decides.
    private func sheetGaps(_ book: Workbook) -> JSONValue? {
        let gaps = SheetGap.find(in: book, today: now)
        guard !gaps.isEmpty else { return nil }
        return .array(gaps.prefix(6).map { gap in
            .string("\(gap.sheet)!\(gap.total) is \(gap.formula) and doesn't count \(gap.missed)" + (gap.label.isEmpty ? "" : " “\(gap.label)”") + " (\(gap.shows)), right before it. If it belongs there, write the formula again with it, and correct every number already taken from that total, in other pages and in your answer.")
        })
    }

    /// As many lines as fit in `limit` characters, and how many rows don't.
    private func fitting(_ lines: [String], limit: Int) -> (text: String, left: Int) {
        var size = 0
        let kept = lines.prefix { line in
            size += line.count + 1
            return size <= limit
        }
        return (kept.joined(separator: "\n"), lines.count - kept.count)
    }

    func readSheet(_ args: JSONValue) -> Outcome {
        trying {
            let spot = try sheetSpot(args)
            var response: [String: JSONValue] = [
                "page_id": .string(spot.page.uuid.uuidString),
                "sheet": .string(spot.sheet.name),
                "sheets": .array(spot.book.sheets.map { .string($0.name) }),
            ]
            let charts = spot.sheet.charts.map { chart in JSONValue.string("\(chart.kind.rawValue) of \(chart.range)" + (chart.title.isEmpty ? "" : ": \(chart.title)")) }
            if !charts.isEmpty { response["charts"] = .array(charts) }
            guard let extent = spot.sheet.usedExtent else {
                response["cells"] = "(empty)"
                return Outcome(response: .object(response))
            }
            let used = SheetRange(CellAddress(column: 0, row: 0), extent)
            response["used"] = .string(used.description)
            var range = used
            if let text = args["range"]?.stringValue, !text.isEmpty {
                let asked = try sheetRange(text)
                guard asked.low.row <= extent.row, asked.low.column <= extent.column else {
                    response["cells"] = "(empty)"
                    return Outcome(response: .object(response))
                }
                range = SheetRange(asked.low, CellAddress(column: min(asked.high.column, extent.column), row: min(asked.high.row, extent.row)))
            }
            let (text, left) = fitting(cellLines(spot.book, sheet: spot.index, in: range), limit: 12000)
            response["cells"] = .string(text.isEmpty && left == 0 ? "(empty)" : text)
            if let gaps = sheetGaps(spot.book) { response["check_totals"] = gaps }
            if left > 0 {
                response["left_out"] = .number(Double(left))
                response["note"] = "More rows are left: ask for them with range."
            }
            return Outcome(response: .object(response))
        }
    }

    // MARK: Making

    func makeSpreadsheet(_ args: JSONValue) -> Outcome {
        trying {
            let title = (args["title"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw ToolFailure("A title is needed.") }
            let parent = try parentPage(args)
            try refuseTwin(of: title, in: parent)
            let rows = (args["rows"]?.arrayValue ?? []).map { row in (row.arrayValue ?? [row]).map { $0.stringValue ?? "" } }
            guard rows.count <= Sheet.maxRows, rows.allSatisfy({ $0.count <= Sheet.maxColumns }) else {
                throw ToolFailure("A sheet holds at most \(Sheet.maxRows) rows and \(Sheet.maxColumns) columns.")
            }
            let name = (args["sheet"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let page = repository.createPage(title: String(title.prefix(200)), icon: Self.sheetIcon, parent: parent)
            let block = repository.insertSheet(in: page, after: nil, sheetName: name.isEmpty ? "Sheet 1" : name)
            var book = block.workbook
            book.paste(rows: rows, sheet: 0, at: CellAddress(column: 0, row: 0))
            repository.setWorkbook(block, book)
            let change = AssistantChange(
                kind: .createdPage, pageID: page.uuid, pageTitle: page.title, detail: "1", createdPageIDs: [page.uuid]
            )
            var response: [String: JSONValue] = [
                "created_page_id": .string(page.uuid.uuidString),
                "path": .string(path(of: page)),
                "sheet": .string(book.sheets[0].name),
            ]
            if let extent = book.sheets[0].usedExtent {
                let (text, left) = fitting(cellLines(book, sheet: 0, in: SheetRange(CellAddress(column: 0, row: 0), extent)), limit: 3000)
                response["cells"] = .string(text)
                if left > 0 { response["not_shown_rows"] = .number(Double(left)) }
            }
            if let gaps = sheetGaps(book) { response["check_totals"] = gaps }
            let errors = sheetErrors(book)
            if !errors.isEmpty { response["errors"] = .array(errors.prefix(10).map(JSONValue.string)) }
            return Outcome(response: .object(response), change: change)
        }
    }

    // MARK: Writing

    func writeCells(_ args: JSONValue) -> Outcome {
        trying {
            var spot = try sheetSpot(args)
            let specs = args["cells"]?.arrayValue ?? []
            guard !specs.isEmpty else { throw ToolFailure("No cells to write.") }
            guard specs.count <= 1000 else { throw ToolFailure("Write at most 1000 cells at a time.") }
            // Every address is read first, so nothing is written halfway.
            let cells = try specs.map { spec -> (CellAddress, String) in
                let text = spec["cell"]?.stringValue ?? ""
                guard let address = CellAddress(text), address.row < Sheet.maxRows, address.column < Sheet.maxColumns else {
                    throw ToolFailure("“\(text)” isn't a cell. Nothing was written; name them like B2.")
                }
                return (address, spec["value"]?.stringValue ?? "")
            }
            let before = spot.sheet
            for (address, value) in cells { spot.book.sheets[spot.index][address].input = value }
            var response: [String: JSONValue] = ["written": .number(Double(Set(cells.map(\.0)).count))]
            let calculator = SheetCalculator(spot.book, today: now)
            let shown = cells.prefix(60).map { address, _ -> String in
                let input = spot.sheet[address].input
                let value = calculator.display(sheet: spot.index, address)
                return "\(address): \(input.isEmpty ? "(cleared)" : value)" + (input.hasPrefix("=") ? " (\(input))" : "")
            }
            response["cells"] = .array(shown.map(JSONValue.string))
            return keep(spot, was: before, changing: cells.map(\.0), chart: nil, response: response)
        }
    }

    func addChart(_ args: JSONValue) -> Outcome {
        trying {
            var spot = try sheetSpot(args)
            let range = try sheetRange(args["range"]?.stringValue ?? "")
            let kinds = SheetChart.Kind.allCases
            guard let kind = SheetChart.Kind(rawValue: (args["kind"]?.stringValue ?? "").lowercased()) else {
                throw ToolFailure("Kind must be one of: \(kinds.map(\.rawValue).joined(separator: ", ")).")
            }
            let data = SheetCalculator(spot.book, today: now).chartData(sheet: spot.index, range)
            guard !data.isEmpty else { throw ToolFailure("There are no numbers in \(range) to draw.") }
            let before = spot.sheet
            let title = (args["title"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let origin = chartOrigin(under: range, in: spot.sheet)
            let chart = SheetChart(kind: kind, title: title, range: range, x: origin.x, y: origin.y)
            spot.book.sheets[spot.index].charts.append(chart)
            // The sheet reaches down to it, so it can be scrolled to.
            let lastRow = Int(((origin.y + Self.chartHeight) / Self.rowHeight).rounded(.up)) + 1
            spot.book.sheets[spot.index].rows = min(max(spot.sheet.rows, lastRow), Sheet.maxRows)
            return keep(spot, was: before, changing: [], chart: chart.id, response: [
                "chart": .string("\(kind.rawValue) of \(range)"),
                "points": .number(Double(data.labels.count)),
                "series": .array(data.series.map { .string($0.name) }),
            ])
        }
    }

    /// The sizes the app draws a sheet with, to lay a chart under its cells.
    private static let rowHeight = 36.0
    private static let columnWidth = 104.0
    private static let chartHeight = 224.0

    /// Under its cells, past any chart already there.
    private func chartOrigin(under range: SheetRange, in sheet: Sheet) -> (x: Double, y: Double) {
        let left = (0..<range.low.column).reduce(0.0) { $0 + (sheet.widths[CellAddress.columnName($1)] ?? Self.columnWidth) }
        var y = Double(range.high.row + 1) * Self.rowHeight + 18
        while sheet.charts.contains(where: { abs($0.y - y) < 40 && abs($0.x - left) < 200 }) { y += Self.chartHeight + 18 }
        return (left + 8, y)
    }

    /// Stores a changed workbook as part of the spreadsheet's one card for this answer. What was
    /// there before the answer's first write of a cell is what Undo puts back.
    private func keep(_ spot: SheetSpot, was sheet: Sheet, changing cells: [CellAddress], chart: String?, response: [String: JSONValue]) -> Outcome {
        let id = spot.block.uuid
        var card = edits.sheets[id] ?? (UUID(), ChangeMemory.SheetBefore(block: id))
        let tab = card.before.tabs.firstIndex { $0.id == sheet.id } ?? {
            card.before.tabs.append(.init(id: sheet.id, cells: [:], rows: sheet.rows, columns: sheet.columns))
            return card.before.tabs.count - 1
        }()
        for address in cells where card.before.tabs[tab].cells[address.description] == nil {
            card.before.tabs[tab].cells[address.description] = sheet[address]
        }
        if let chart { card.before.charts.append(chart) }
        edits.sheets[id] = card
        repository.setWorkbook(spot.block, spot.book)

        var memory = ChangeMemory(action: .sheet)
        memory.sheet = card.before
        var response = response
        response["page_id"] = .string(spot.page.uuid.uuidString)
        response["sheet"] = .string(spot.sheet.name)
        if let gaps = sheetGaps(spot.book) { response["check_totals"] = gaps }
        let errors = sheetErrors(spot.book)
        if !errors.isEmpty { response["errors"] = .array(errors.prefix(10).map(JSONValue.string)) }
        return Outcome(response: .object(response), change: AssistantChange(
            id: card.card, kind: .editedSheet, pageID: spot.page.uuid, pageTitle: spot.page.title,
            detail: String(card.before.cellCount), blockID: id, memory: memory
        ))
    }

    /// Puts the cells back, takes the charts away and gives each sheet its size again, unless
    /// something written since needs the room.
    func undoSheet(_ change: AssistantChange) {
        guard let before = change.memory?.sheet else { return }
        edits.sheets[before.block] = nil
        guard let block = block(with: before.block), block.type == .sheet else { return }
        var book = block.workbook
        for tab in before.tabs {
            guard let index = book.sheets.firstIndex(where: { $0.id == tab.id }) else { continue }
            for (name, cell) in tab.cells {
                if let address = CellAddress(name) { book.sheets[index][address] = cell }
            }
            book.sheets[index].charts.removeAll { before.charts.contains($0.id) }
            let extent = book.sheets[index].usedExtent
            book.sheets[index].rows = max(tab.rows, (extent?.row ?? 0) + 1)
            book.sheets[index].columns = max(tab.columns, (extent?.column ?? 0) + 1)
        }
        repository.setWorkbook(block, book)
    }

    // MARK: Declarations

    nonisolated private static let sheetPageSchema: JSONValue = ["type": "string", "description": "Page id; omit for the open page."]
    nonisolated private static let tabSchema: JSONValue = ["type": "string", "description": "A sheet's name; omit for the first."]

    nonisolated static let sheetDeclarations: [JSONValue] = [
        [
            "name": "read_sheet",
            "description": "Reads a spreadsheet's cells: what each shows, and its formula in parentheses.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": sheetPageSchema,
                    "sheet": tabSchema,
                    "range": ["type": "string", "description": "Like A1:D20; omit for all of it."],
                ],
            ],
        ],
        [
            "name": "make_spreadsheet",
            "description": "Makes a spreadsheet page: sums, budgets, grades, anything with formulas. For things with a status and dates use create_database.",
            "parameters": [
                "type": "object",
                "properties": [
                    "title": ["type": "string"],
                    "parent": ["type": "string", "description": "Page id; omit for the top level."],
                    "sheet": ["type": "string", "description": "The sheet's name, in the person's language."],
                    "rows": [
                        "type": "array",
                        "items": ["type": "array", "items": ["type": "string"]],
                        "description": "Rows from A1, each a list of cells: words, numbers, or formulas with English names and commas, like \"=SUM(B2:B9)\".",
                    ],
                ],
                "required": ["title", "rows"],
            ],
        ],
        [
            "name": "write_cells",
            "description": "Writes cells of a spreadsheet, keeping how they are drawn. Returns what they show.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": sheetPageSchema,
                    "sheet": tabSchema,
                    "cells": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "cell": ["type": "string", "description": "Like B2."],
                                "value": ["type": "string", "description": "Words, a number or a formula; empty clears it."],
                            ],
                            "required": ["cell", "value"],
                        ],
                    ],
                ],
                "required": ["cells"],
            ],
        ],
        [
            "name": "add_chart",
            "description": "Draws a chart of some cells, under them. Include the row of names and the column of labels in the range.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": sheetPageSchema,
                    "sheet": tabSchema,
                    "range": ["type": "string", "description": "Like A1:B7."],
                    "kind": ["type": "string", "enum": .array(SheetChart.Kind.allCases.map { .string($0.rawValue) })],
                    "title": ["type": "string"],
                ],
                "required": ["range", "kind"],
            ],
        ],
    ]
}
