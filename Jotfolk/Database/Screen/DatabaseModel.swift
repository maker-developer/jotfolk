import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// What a page's menu asks of the database it shows.
enum DatabaseRequest: Equatable { case find, importFile }

/// A database on screen: the view chosen, the rows picked, the cell being written, and every
/// step to undo.
@Observable
final class DatabaseModel {
    let page: Page
    let database: Database
    let repository: PageRepository

    var viewID: UUID?

    // Finding
    var isFinding = false
    var query = ""

    // Picking rows
    private(set) var isPicking = false
    var picked: Set<UUID> = []

    // Writing in a cell
    struct Spot: Equatable { var row: UUID; var property: UUID }
    private(set) var spot: Spot?
    var draft = ""

    /// Writing new rows, one line each.
    var isCapturing = false
    /// What rows written now start with (a board's column, a calendar's day).
    var captureValues: [UUID: CellValue] = [:]

    /// Groups folded, by view.
    var folded: Set<String> = []

    init(page: Page, database: Database, repository: PageRepository) {
        self.page = page
        self.database = database
        self.repository = repository
    }

    var views: [ViewDefinition] { database.orderedViews }
    var view: ViewDefinition? { views.first { $0.uuid == viewID } ?? views.first }

    func rows(in view: ViewDefinition?) -> [Page] {
        let rows = repository.rows(of: database, in: view)
        let text = query.trimmingCharacters(in: .whitespaces)
        guard isFinding, !text.isEmpty else { return rows }
        let properties = database.orderedProperties
        return rows.filter { repository.row($0, contains: text, properties: properties) }
    }

    func update(_ view: ViewDefinition?, _ change: (inout ViewConfig) -> Void) {
        guard let view else { return }
        var config = view.settings
        change(&config)
        guard config != view.settings else { return }
        withAnimation(Theme.Motion.quick) { repository.setSettings(config, of: view) }
    }

    // MARK: - Changing, and going back

    private struct Step {
        var rows: (before: [RowState], after: [RowState])
        var property: (before: PropertyState, after: PropertyState)?
    }

    private var done: [Step] = []
    private var undone: [Step] = []
    var canUndo: Bool { !done.isEmpty }
    var canRedo: Bool { !undone.isEmpty }

    /// Changes rows as one step to undo. `rows`: the ones it may change; rows it makes are
    /// what it returns.
    @discardableResult
    func change(_ rows: [Page], property: PropertyDefinition? = nil, animated: Bool = true, _ work: () -> [Page]) -> [Page] {
        let before = rows.map(repository.state(of:))
        let propertyBefore = property.map(repository.state(of:))
        let made = animated ? withAnimation(Theme.Motion.quick, work) : work()
        // Taking back a new row is putting it in the trash.
        let after = (rows + made).map(repository.state(of:))
        let fresh = made.map { row -> RowState in
            var state = repository.state(of: row)
            state.isTrashed = true
            return state
        }
        let propertyAfter = property.map(repository.state(of:))
        guard before + fresh != after || propertyBefore != propertyAfter else { return made }
        var step = Step(rows: (before + fresh, after))
        if let propertyBefore, let propertyAfter { step.property = (propertyBefore, propertyAfter) }
        done.append(step)
        if done.count > 100 { done.removeFirst() }
        undone = []
        return made
    }

    func undo() {
        stopWriting(saving: false)
        guard let step = done.popLast() else { return }
        apply(rows: step.rows.before, property: step.property?.before)
        undone.append(step)
        Sounds.play(.undo)
    }

    func redo() {
        stopWriting(saving: false)
        guard let step = undone.popLast() else { return }
        apply(rows: step.rows.after, property: step.property?.after)
        done.append(step)
    }

    private func apply(rows: [RowState], property: PropertyState?) {
        withAnimation(Theme.Motion.quick) {
            if let property { repository.restore(property, in: database) }
            repository.restore(rows, in: database)
        }
    }

    func set(_ value: CellValue, for property: PropertyDefinition, in rows: [Page]) {
        change(rows) {
            for row in rows { repository.setValue(value, for: property, in: row) }
            return []
        }
    }

    func edit(_ property: PropertyDefinition, in row: Page, _ change: (inout CellValue) -> Void) {
        var value = repository.value(of: property, in: row)
        change(&value)
        set(value, for: property, in: [row])
    }

    // MARK: - Writing in a cell

    /// The kinds written with the keyboard.
    static func isTyped(_ type: PropertyType?) -> Bool { type == nil || type == .text || type == .number || type == .url }

    func write(_ row: Page, _ property: UUID) {
        stopWriting()
        isCapturing = false
        spot = Spot(row: row.uuid, property: property)
        draft = text(of: property, in: row)
    }

    private func text(of id: UUID, in row: Page) -> String {
        guard let property = database.property(id) else { return row.title }
        let value = repository.value(of: property, in: row)
        switch property.type {
        case .number: return value.number.map { SheetNumber.formatted($0, .automatic) } ?? ""
        case .url: return value.url
        default: return value.text
        }
    }

    func stopWriting(saving: Bool = true) {
        guard let spot else { return }
        self.spot = nil
        guard saving, let row = database.liveRows.first(where: { $0.uuid == spot.row }) else { return }
        guard let property = database.property(spot.property) else {
            let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            if title != row.title { change([row]) { repository.rename(row, to: title); return [] } }
            return
        }
        edit(property, in: row) { value in
            switch property.type {
            case .number:
                let words = draft.trimmingCharacters(in: .whitespaces)
                if words.isEmpty { value.number = nil } else if let read = SheetNumber.parse(words) {
                    value.number = read.format == .percent ? read.value * 100 : read.value
                }
            case .url: value.url = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            default: value.text = draft
            }
        }
    }

    /// On to the cell below, or to the next one written with the keyboard to the right.
    func writeNext(down: Bool, rows: [Page], columns: [UUID]) {
        guard let spot, let place = rows.firstIndex(where: { $0.uuid == spot.row }) else { return stopWriting() }
        if down {
            guard place + 1 < rows.count else { return stopWriting() }
            write(rows[place + 1], spot.property)
        } else {
            let typed = columns.filter { $0 == DatabaseField.title || Self.isTyped(database.property($0)?.type ?? .date) }
            guard let column = typed.firstIndex(of: spot.property) else { return stopWriting() }
            if column + 1 < typed.count { write(rows[place], typed[column + 1]) }
            else if place + 1 < rows.count { write(rows[place + 1], typed[0]) }
            else { stopWriting() }
        }
    }

    // MARK: - New rows

    func capture(with values: [UUID: CellValue] = [:]) {
        stopWriting()
        stopPicking()
        captureValues = values
        isCapturing = true
    }

    var quickFields: [QuickRow.Field] {
        database.orderedProperties.map { QuickRow.Field(id: $0.uuid, name: $0.name, type: $0.type, options: $0.settings.options) }
    }

    func read(_ line: String, keeping: Set<String> = []) -> QuickRow {
        QuickRow.read(line, fields: quickFields, keeping: keeping, monthFirst: Self.monthFirst)
    }

    static var monthFirst: Bool { Locale.current.region?.identifier == "US" }

    /// Adds a row for each line written.
    @discardableResult
    func add(lines: [String], keeping: Set<String> = []) -> [Page] {
        let start = repository.startingValues(in: database, view: view)
        let template = view?.settings.defaultTemplate.flatMap { id in database.templates.first { $0.uuid == id } }
        return change([]) {
            var items: [(title: String, values: [UUID: CellValue])] = []
            for line in lines {
                let row = read(line, keeping: keeping)
                var values = start.merging(captureValues) { _, new in new }
                for found in row.found {
                    guard let property = database.property(found.property) else { continue }
                    var value = found.value
                    if let name = found.newOption { value.optionIDs = [repository.addOption(name, to: property).id] }
                    if property.type == .multiSelect { value.optionIDs = (values[property.uuid]?.optionIDs ?? []) + value.optionIDs }
                    values[property.uuid] = value
                }
                items.append((row.title, values))
            }
            guard let template else { return repository.addRows(items, to: database) }
            return items.map { item in
                let row = repository.addRow(from: template, to: database, values: item.values)
                if !item.title.isEmpty { repository.rename(row, to: item.title) }
                return row
            }
        }
    }

    // MARK: - Picking

    func pick(_ row: Page? = nil) {
        stopWriting()
        isCapturing = false
        withAnimation(Theme.Motion.quick) {
            isPicking = true
            picked = row.map { [$0.uuid] } ?? []
        }
    }

    func stopPicking() {
        guard isPicking else { return }
        withAnimation(Theme.Motion.quick) {
            isPicking = false
            picked = []
        }
    }

    func togglePicked(_ row: Page) { picked.formSymmetricDifference([row.uuid]) }

    var pickedRows: [Page] { database.liveRows.filter { picked.contains($0.uuid) } }

    func delete(_ rows: [Page]) {
        Sounds.delete()
        change(rows) {
            for row in rows { repository.deleteRow(row) }
            return []
        }
        picked.subtract(rows.map(\.uuid))
    }

    func duplicate(_ rows: [Page]) {
        change([]) { rows.compactMap(repository.duplicateRow) }
    }

    // MARK: - Tables from files

    /// Adds a table; an untouched database takes its columns.
    func bring(_ plan: TablePlan, named name: String) {
        if repository.isUntouched(database) {
            withAnimation(Theme.Motion.standard) { _ = repository.fill(database, from: plan, names: .localized) }
        } else {
            change([]) { repository.add(plan, to: database, names: .localized) }
        }
        if page.title.isEmpty { repository.rename(page, to: name) }
        Sounds.play(.create)
    }
}

/// Reads an Excel file or a table as text.
enum TableFile {
    static func workbook(_ url: URL) -> Workbook? {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        if url.pathExtension.lowercased() == "xlsx" { return try? Workbook(xlsx: data, inflate: ZipExportFiles.inflate) }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) else { return nil }
        var book = Workbook.blank(sheetName: url.deletingPathExtension().lastPathComponent)
        book.paste(rows: SheetText.rows(text), sheet: 0, at: CellAddress(column: 0, row: 0))
        return book
    }

    static func plan(_ book: Workbook, sheet: Int = 0) -> TablePlan? {
        TablePlan(book, sheet: sheet, monthFirst: DatabaseModel.monthFirst) { String(localized: "Column \($0 + 1)") }
    }
}

/// The databases as spreadsheet formulas read them, `=BASE("Clientes"; "Valor")`.
enum DatabaseFormulas {
    /// What was read a moment ago: a sheet asks for the same one from many cells at once.
    private static var recent: [String: (read: Date, table: SheetTable?)] = [:]

    static func connect() {
        SheetTables.source = { name in
            guard Thread.isMainThread else { return nil }
            return MainActor.assumeIsolated { table(name) }
        }
    }

    private static func table(_ name: String) -> SheetTable? {
        if let kept = recent[name], Date.now.timeIntervalSince(kept.read) < 1 { return kept.table }
        guard let context = AccountSpaces.shared.current?.container.mainContext else { return nil }
        let table = PageRepository(context: context).sheetTable(named: name, titleColumn: String(localized: "Name"))
        recent[name] = (.now, table)
        return table
    }
}
