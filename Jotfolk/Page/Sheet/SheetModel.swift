import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// A spreadsheet on screen: its workbook with the values worked out, the cells chosen and what
/// is being written. Every change goes through `apply`, which saves it as one step to undo.
@Observable
final class SheetModel {
    let block: Block
    let editor: PageEditor

    private(set) var workbook: Workbook
    private(set) var calculator: SheetCalculator
    /// The block's payload as this last read or wrote it, to notice changes from elsewhere
    /// (undo, another device).
    @ObservationIgnored private var payload: Data
    @ObservationIgnored private var faces: [CellAddress: Face] = [:]
    @ObservationIgnored private var spans: [String: ClosedRange<Double>?] = [:]

    private(set) var index = 0
    var selection = SheetRange(CellAddress(column: 0, row: 0))

    // Writing
    private(set) var isWriting = false
    var draft = ""
    /// The caret in the draft, in UTF-16.
    var caret = 0
    var usesNumberPad = false
    /// The cells last tapped into the formula, and where they are written in it.
    private(set) var pointed: (range: SheetRange, place: NSRange)?

    // Finding
    var isFinding = false
    var query = "" { didSet { find() } }
    private(set) var found: [CellAddress] = []
    private(set) var foundIndex = 0

    /// A cell to scroll to; the grid takes it.
    var reveal: CellAddress?

    /// Cells copied or cut in the app, with their formulas and looks.
    static var clip: SheetClip?
    private(set) var cutRange: SheetRange?

    init(block: Block, editor: PageEditor) {
        self.block = block
        self.editor = editor
        let workbook = block.workbook
        self.workbook = workbook
        calculator = SheetCalculator(workbook)
        payload = block.payload
        draft = workbook.sheets[0][CellAddress(column: 0, row: 0)].input
    }

    var sheet: Sheet { workbook.sheets[index] }
    var active: CellAddress { selection.low }
    var cell: SheetCell { sheet[active] }
    var isEmpty: Bool { workbook.sheets.count == 1 && sheet.cells.isEmpty && sheet.charts.isEmpty }
    var rowCount: Int { min(max(sheet.rows, 200) + 20, Sheet.maxRows) }
    var columnCount: Int { min(max(sheet.columns, 26), Sheet.maxColumns) }

    // MARK: - Changing

    func apply(_ change: (inout Workbook) -> Void) {
        var book = workbook
        change(&book)
        guard book != workbook else { return }
        editor.editSheet(block) { $0 = book }
        payload = block.payload
        take(book)
    }

    /// Takes in a change made elsewhere.
    func refresh() {
        guard block.payload != payload else { return }
        payload = block.payload
        take(block.workbook)
        if !isWriting { draft = cell.input }
    }

    private func take(_ book: Workbook) {
        workbook = book
        index = min(index, book.sheets.count - 1)
        calculator = SheetCalculator(book)
        faces = [:]
        spans = [:]
        if isFinding { find() }
    }

    func edit(_ change: (inout SheetCell) -> Void) {
        commit()
        apply { $0.edit(sheet: index, selection, change) }
        draft = cell.input
    }

    func undo() { stopWriting(saving: false); editor.undo(); refresh() }
    func redo() { stopWriting(saving: false); editor.redo(); refresh() }

    // MARK: - What cells show

    struct Face {
        var text: String
        var cell: SheetCell
        var alignment: TextAlignment
        var isNumber: Bool
        var isError: Bool
    }

    func face(_ address: CellAddress) -> Face {
        if let known = faces[address] { return known }
        let stored = sheet[address]
        let value = stored.input.isEmpty ? SheetValue.empty : calculator.value(sheet: index, address)
        var isNumber = false
        var alignment: TextAlignment = .leading
        switch value {
        case .number: isNumber = true; alignment = .trailing
        case .bool, .error: alignment = .center
        case .text(let text) where SheetDate.parse(text) != nil: alignment = .trailing
        default: break
        }
        switch stored.align {
        case .left: alignment = .leading
        case .center: alignment = .center
        case .right: alignment = .trailing
        case nil: break
        }
        let face = Face(text: stored.input.isEmpty ? "" : calculator.display(sheet: index, address), cell: stored,
                        alignment: alignment, isNumber: isNumber, isError: value.isError)
        faces[address] = face
        return face
    }

    /// How far along its rule's cells a number is, from 0 to 1.
    func share(of address: CellAddress, in rule: SheetRule) -> Double? {
        guard case .number(let number) = calculator.value(sheet: index, address) else { return nil }
        let span: ClosedRange<Double>?
        if let known = spans[rule.id] { span = known } else {
            let summary = calculator.summary(sheet: index, rule.range)
            span = summary.numbers == 0 ? nil : (rule.kind == .bars ? min(summary.low, 0) : summary.low)...max(summary.high, rule.kind == .bars ? 0 : summary.high)
            spans[rule.id] = .some(span)
        }
        guard let span else { return nil }
        guard span.upperBound > span.lowerBound else { return 1 }
        return (number - span.lowerBound) / (span.upperBound - span.lowerBound)
    }

    // MARK: - Choosing

    func select(_ range: SheetRange) {
        commit()
        isWriting = false
        pointed = nil
        selection = range
        draft = cell.input
        caret = draft.utf16.count
    }

    /// A tap on a cell: into the formula being written, or chosen; the one already chosen is
    /// written in.
    func tap(_ address: CellAddress, canEdit: Bool) {
        if isWriting, point(at: SheetRange(address)) { return }
        if canEdit, !isWriting, selection == SheetRange(address) { return write() }
        select(SheetRange(address))
    }

    func move(columns: Int, rows: Int, extending: Bool = false) {
        let from = extending ? selection.high : active
        let to = CellAddress(column: min(max(from.column + columns, 0), columnCount - 1), row: min(max(from.row + rows, 0), rowCount - 1))
        select(extending ? SheetRange(selection.low, to) : SheetRange(to))
        reveal = to
    }

    func show(sheet new: Int) {
        guard new != index, workbook.sheets.indices.contains(new) else { return }
        commit()
        isWriting = false
        pointed = nil
        index = new
        faces = [:]
        spans = [:]
        selection = SheetRange(CellAddress(column: 0, row: 0))
        draft = cell.input
        if isFinding { find() }
    }

    // MARK: - Writing

    func write(starting text: String? = nil) {
        if !selection.isSingle { selection = SheetRange(active) }
        draft = text ?? cell.input
        caret = draft.utf16.count
        pointed = nil
        // Under a column of numbers, more numbers come.
        let above = active.row > 0 ? CellAddress(column: active.column, row: active.row - 1) : active
        usesNumberPad = draft.isEmpty && calculator.isNumber(sheet: index, above)
        isWriting = true
        reveal = active
    }

    func stopWriting(saving: Bool = true) {
        if saving { commit() } else { draft = cell.input }
        isWriting = false
        pointed = nil
    }

    /// Saves what's written, closing any bracket left open.
    func commit() {
        guard isWriting else { return }
        pointed = nil
        guard draft != cell.input else { return }
        var text = draft
        if text.hasPrefix("=") {
            var open = 0, isQuoted = false
            for character in text {
                if character == "\"" { isQuoted.toggle() }
                if !isQuoted { open += character == "(" ? 1 : character == ")" ? -1 : 0 }
            }
            if isQuoted { text += "\"" }
            if open > 0 { text += String(repeating: ")", count: open) }
        }
        draft = text
        apply { $0.sheets[index][active].input = text }
    }

    /// Saves and goes on to the next cell, still writing.
    func next(columns: Int, rows: Int) {
        commit()
        let keepsPad = usesNumberPad
        let to = CellAddress(column: min(active.column + columns, columnCount - 1), row: min(active.row + rows, rowCount - 1))
        selection = SheetRange(to)
        write()
        usesNumberPad = keepsPad
    }

    /// Types at the caret.
    func type(_ text: String) {
        let whole = draft as NSString
        let place = min(caret, whole.length)
        draft = whole.replacingCharacters(in: NSRange(location: place, length: 0), with: text)
        caret = place + text.utf16.count
        pointed = nil
    }

    /// Puts cells in the formula where the caret is, if cells can go there. The cells just put
    /// there are swapped for the new ones.
    @discardableResult
    func point(at range: SheetRange) -> Bool {
        guard draft.hasPrefix("=") else { return false }
        let whole = draft as NSString
        var place = NSRange(location: min(caret, whole.length), length: 0)
        if let pointed, pointed.place.upperBound == caret {
            place = pointed.place
        } else {
            let before = whole.substring(to: place.location).trimmingCharacters(in: .whitespaces)
            guard let last = before.last, "=(+-*/×÷,;:&^<>".contains(last) else { return false }
        }
        draft = whole.replacingCharacters(in: place, with: range.description)
        let written = NSRange(location: place.location, length: range.description.utf16.count)
        caret = written.upperBound
        pointed = (range, written)
        return true
    }

    func pointEnded() { pointed = nil }

    /// The word before the caret, when it could be the start of a function.
    private var word: NSRange? {
        guard draft.hasPrefix("=") else { return nil }
        let whole = draft as NSString
        var start = min(caret, whole.length)
        let end = start
        while start > 1, let scalar = UnicodeScalar(whole.character(at: start - 1)), CharacterSet.letters.contains(scalar) || scalar == "." { start -= 1 }
        return end > start ? NSRange(location: start, length: end - start) : nil
    }

    var suggestions: [SheetFunction] {
        guard isWriting, let word else { return [] }
        return Array(SheetFunctionGuide.matching((draft as NSString).substring(with: word), spanish: SheetWords.isSpanish).prefix(8))
    }

    /// The function whose brackets the caret is in.
    var openFunction: SheetFunction? {
        guard isWriting, draft.hasPrefix("=") else { return nil }
        var depth = 0
        let before = Array((draft as NSString).substring(to: min(caret, draft.utf16.count)))
        for place in before.indices.reversed() {
            if before[place] == ")" { depth += 1 }
            guard before[place] == "(" else { continue }
            if depth > 0 { depth -= 1; continue }
            let name = String(before[..<place].reversed().prefix { $0.isLetter || $0.isNumber || $0 == "." }.reversed())
            return SheetFunctionGuide.function(named: name)
        }
        return nil
    }

    func insert(_ function: SheetFunction) {
        if !isWriting { write(starting: cell.input.hasPrefix("=") ? nil : "=") }
        if !draft.hasPrefix("=") { draft = "="; caret = 1 }
        let isBare = function.arguments(spanish: false).isEmpty
        let text = function.title(spanish: SheetWords.isSpanish) + (isBare ? "()" : "(")
        let place = word ?? NSRange(location: min(caret, draft.utf16.count), length: 0)
        draft = (draft as NSString).replacingCharacters(in: place, with: text)
        caret = place.location + text.utf16.count
        pointed = nil
    }

    // MARK: - Doing

    /// A function of the numbers chosen, under each of their columns; or of the numbers above or
    /// beside the cell; or started, to point at cells.
    func total(_ name: String) {
        guard let function = SheetFunctionGuide.function(named: name) else { return }
        commit()
        isWriting = false
        let word = function.title(spanish: SheetWords.isSpanish)
        func isNumber(_ cell: CellAddress) -> Bool { calculator.isNumber(sheet: index, cell) }
        if !selection.isSingle {
            var last = min(selection.high.row, sheet.usedExtent?.row ?? 0)
            while last > selection.low.row, !selection.columns.contains(where: { !sheet[CellAddress(column: $0, row: last)].input.isEmpty }) { last -= 1 }
            // An empty last row chosen with the numbers is where the total goes.
            let row = min(last + 1, Sheet.maxRows - 1)
            let columns = selection.columns.filter { column in (selection.low.row...last).contains { isNumber(CellAddress(column: column, row: $0)) } }
            guard let first = columns.first, let end = columns.last else { return }
            let top = selection.low.row
            apply { book in
                for column in columns {
                    let range = SheetRange(CellAddress(column: column, row: top), CellAddress(column: column, row: last))
                    let to = CellAddress(column: column, row: row)
                    guard book.sheets[index][to].input.isEmpty else { continue }
                    book.sheets[index][to].input = "=\(word)(\(range))"
                    book.sheets[index][to].bold = true
                }
            }
            selection = SheetRange(CellAddress(column: first, row: row), CellAddress(column: end, row: row))
            draft = cell.input
            reveal = active
            return
        }
        let at = active
        var top = at.row, left = at.column
        while top > 0, isNumber(CellAddress(column: at.column, row: top - 1)) { top -= 1 }
        while left > 0, isNumber(CellAddress(column: left - 1, row: at.row)) { left -= 1 }
        let range = top < at.row ? SheetRange(CellAddress(column: at.column, row: top), CellAddress(column: at.column, row: at.row - 1))
            : left < at.column ? SheetRange(CellAddress(column: left, row: at.row), CellAddress(column: at.column - 1, row: at.row)) : nil
        if let range, cell.input.isEmpty {
            edit { $0.input = "=\(word)(\(range))" }
        } else {
            write(starting: "=")
            insert(function)
        }
    }

    func fill(to end: CellAddress) {
        guard !selection.contains(end) else { return }
        let from = selection
        apply { $0.fill(sheet: index, from: from, to: end) }
        let down = max(end.row - from.high.row, from.low.row - end.row), across = max(end.column - from.high.column, from.low.column - end.column)
        selection = down >= across
            ? SheetRange(CellAddress(column: from.low.column, row: min(from.low.row, end.row)), CellAddress(column: from.high.column, row: max(from.high.row, end.row)))
            : SheetRange(CellAddress(column: min(from.low.column, end.column), row: from.low.row), CellAddress(column: max(from.high.column, end.column), row: from.high.row))
        draft = cell.input
    }

    /// The cells to act on when only one is chosen: the block it's in.
    var region: SheetRange { selection.isSingle ? workbook.region(sheet: index, around: active) : selection }

    func sort(ascending: Bool) {
        commit()
        isWriting = false
        let range = region, column = active.column
        let hasHeader = workbook.hasHeader(sheet: index, range)
        apply { $0.sort(sheet: index, range, by: column, ascending: ascending, keepsHeader: hasHeader) }
        draft = cell.input
    }

    func setRule(_ kind: SheetRule.Kind?, _ color: OptionColor = .blue) {
        commit()
        let range = region
        apply { book in
            book.sheets[index].rules.removeAll { rule in rule.range.cells.contains(where: range.contains) }
            if let kind { book.sheets[index].rules.append(SheetRule(kind: kind, range: range, color: color)) }
        }
    }

    /// A chart of the block, under it. Answers its id.
    func addChart(origin: CGPoint) -> String? {
        commit()
        isWriting = false
        let range = region
        guard !calculator.chartData(sheet: index, range).isEmpty else { return nil }
        let chart = SheetChart(range: range, x: origin.x, y: origin.y)
        apply { $0.sheets[index].charts.append(chart) }
        return chart.id
    }

    func editChart(_ id: String, _ change: (inout SheetChart) -> Void) {
        apply { book in
            guard let place = book.sheets[index].charts.firstIndex(where: { $0.id == id }) else { return }
            change(&book.sheets[index].charts[place])
        }
    }

    // MARK: Copying

    func copy(cut: Bool = false) {
        commit()
        // A whole column or row copies only what's used of it.
        let used = sheet.usedExtent ?? active
        let end = CellAddress(column: max(min(selection.high.column, used.column), active.column), row: max(min(selection.high.row, used.row), active.row))
        let clip = workbook.clip(sheet: index, selection.isSingle ? selection : SheetRange(active, end), cut: cut)
        Self.clip = clip
        cutRange = cut ? clip.range : nil
        #if os(iOS)
        UIPasteboard.general.string = clip.text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(clip.text, forType: .string)
        #endif
    }

    func paste() {
        commit()
        isWriting = false
        #if os(iOS)
        let text = UIPasteboard.general.string
        #else
        let text = NSPasteboard.general.string(forType: .string)
        #endif
        var covered = selection
        if let clip = Self.clip, text == clip.text {
            let taken = cutRange
            apply { book in
                if clip.isCut, let taken { book.edit(sheet: index, taken) { $0 = SheetCell() } }
                covered = book.paste(clip, sheet: index, at: selection)
            }
            if clip.isCut {
                cutRange = nil
                Self.clip = nil
            }
        } else if let text, !text.isEmpty {
            apply { covered = $0.paste(rows: text.contains("\t") ? SheetText.rows(text, between: "\t") : text.split(separator: "\n", omittingEmptySubsequences: false).map { [String($0)] }, sheet: index, at: active) }
        }
        selection = covered
        draft = cell.input
    }

    func clear() {
        if isWriting { stopWriting(saving: false) }
        edit { $0.input = "" }
    }

    // MARK: Lines

    func insertRows(below: Bool) {
        commit()
        let count = selection.rows.count
        apply { $0.insertRows(sheet: index, at: below ? selection.high.row + 1 : selection.low.row, count: count) }
        draft = cell.input
    }

    func insertColumns(after: Bool) {
        commit()
        let count = selection.columns.count
        apply { $0.insertColumns(sheet: index, at: after ? selection.high.column + 1 : selection.low.column, count: count) }
        draft = cell.input
    }

    func deleteRows() {
        stopWriting(saving: false)
        apply { $0.deleteRows(sheet: index, at: selection.low.row, count: selection.rows.count) }
        select(SheetRange(active))
    }

    func deleteColumns() {
        stopWriting(saving: false)
        apply { $0.deleteColumns(sheet: index, at: selection.low.column, count: selection.columns.count) }
        select(SheetRange(active))
    }

    func setWidth(_ width: Double, of columns: ClosedRange<Int>) {
        apply { book in
            for column in columns { book.sheets[index].widths[CellAddress.columnName(column)] = width }
        }
    }

    // MARK: Finding

    private func find() {
        found = workbook.find(query, sheet: index)
        foundIndex = 0
        if let first = found.first { selection = SheetRange(first); draft = cell.input; reveal = first }
    }

    func findNext(_ step: Int) {
        guard !found.isEmpty else { return }
        foundIndex = (foundIndex + step + found.count) % found.count
        selection = SheetRange(found[foundIndex])
        draft = cell.input
        reveal = active
    }

    // MARK: Files

    /// Takes in a file's sheets: in place of an empty workbook, or after the ones there are.
    func bring(_ book: Workbook) {
        commit()
        isWriting = false
        let replaces = isEmpty
        let first = replaces ? 0 : workbook.sheets.count
        apply { mine in
            if replaces { mine = book; return }
            for sheet in book.sheets {
                var sheet = sheet
                sheet.id = UUID().uuidString
                if mine.index(ofSheetNamed: sheet.name) != nil { sheet.name = mine.freshSheetName(base: sheet.name) }
                mine.sheets.append(sheet)
            }
        }
        index = min(first, workbook.sheets.count - 1)
        faces = [:]
        spans = [:]
        selection = SheetRange(CellAddress(column: 0, row: 0))
        draft = cell.input
        reveal = active
    }
}

/// What depends on the language formulas are written in.
enum SheetWords {
    static var isSpanish: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("es") == true }
    /// What parts a function's values: ";" where the comma is for decimals.
    static var separator: String { isSpanish ? ";" : "," }
}
