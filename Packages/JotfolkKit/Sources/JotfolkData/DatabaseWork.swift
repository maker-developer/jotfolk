import Foundation
import JotfolkCore
import SwiftData

// Working on many rows of a database at once, and taking it all back: what the full-screen
// database asks of the repository.

/// A row as it is at one moment, to go back to it: Undo in a database.
public struct RowState: Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var sortKey: String
    public var isTrashed: Bool
    public var cells: [UUID: RowSnapshot.Cell]
}

/// A property as it is at one moment.
public struct PropertyState: Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var type: PropertyType
    public var sortKey: String
    public var config: Data
}

extension PageRepository {
    // MARK: Going back

    public func state(of row: Page) -> RowState {
        var cells: [UUID: RowSnapshot.Cell] = [:]
        for stored in row.propertyValues ?? [] where !stored.isDeleted {
            cells[stored.propertyUUID] = RowSnapshot.Cell(CellValue(
                text: stored.text, number: stored.number, date: stored.date, dateEnd: stored.dateEnd, bool: stored.bool,
                optionIDs: stored.optionIDs, url: stored.url, related: stored.relatedPageUUIDs
            ))
        }
        return RowState(id: row.uuid, title: row.title, sortKey: row.sortKey, isTrashed: row.trashedAt != nil, cells: cells)
    }

    public func state(of property: PropertyDefinition) -> PropertyState {
        PropertyState(id: property.uuid, name: property.name, type: property.type, sortKey: property.sortKey, config: property.config)
    }

    /// Puts rows back as they were. Rows that no longer exist are left out.
    public func restore(_ states: [RowState], in database: Database) {
        let rows = Dictionary((database.rows ?? []).map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        let properties = Dictionary(database.orderedProperties.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        for state in states {
            guard let row = rows[state.id], !row.isDeleted else { continue }
            let now = self.state(of: row)
            guard now != state else { continue }
            row.title = state.title
            row.sortKey = state.sortKey
            if (row.trashedAt != nil) != state.isTrashed { row.trashedAt = state.isTrashed ? .now : nil }
            for (id, property) in properties where now.cells[id] != state.cells[id] {
                store(state.cells[id]?.value ?? CellValue(), for: property, in: row)
            }
            row.updatedAt = .now
        }
        touch(database)
    }

    public func restore(_ state: PropertyState, in database: Database) {
        guard let property = database.property(state.id) else { return }
        property.name = state.name
        property.typeRaw = state.type.rawValue
        property.sortKey = state.sortKey
        property.config = state.config
        touch(database)
    }

    // MARK: Many rows

    /// Adds rows at the end in one go, however many there are. Choices in the values are ids.
    @discardableResult
    public func addRows(_ items: [(title: String, values: [UUID: CellValue])], to database: Database) -> [Page] {
        guard !items.isEmpty else { return [] }
        let properties = Dictionary(database.orderedProperties.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        let numbered = properties.values.filter { $0.type == .uniqueID }
        var next: [UUID: Double] = [:]
        for property in numbered {
            next[property.uuid] = ((database.rows ?? []).compactMap { row in
                row.isTemplate ? nil : (row.propertyValues ?? []).first { $0.propertyUUID == property.uuid && !$0.isDeleted }?.number
            }.max() ?? 0) + 1
        }
        var key = database.liveRows.last?.sortKey
        var made: [Page] = []
        for item in items {
            let sortKey = FractionalIndex.key(after: key)
            key = sortKey
            let row = Page(title: item.title, kind: .row, sortKey: sortKey)
            context.insert(row)
            row.rowOf = database
            for property in numbered {
                add(CellValue(number: next[property.uuid]), for: property, to: row)
                next[property.uuid]! += 1
            }
            for (id, value) in item.values {
                guard let property = properties[id], !property.type.isComputed, !value.isEmpty(for: property.type) else { continue }
                add(value, for: property, to: row)
            }
            made.append(row)
        }
        touch(database)
        return made
    }

    /// A value of a row that has none yet.
    private func add(_ value: CellValue, for property: PropertyDefinition, to row: Page) {
        let stored = PropertyValue(propertyUUID: property.uuid)
        context.insert(stored)
        stored.row = row
        stored.text = property.type == .relation || property.type == .uniqueID ? "" : value.text
        stored.number = value.number
        stored.date = value.date
        stored.dateEnd = property.type == .date ? value.dateEnd : nil
        stored.bool = value.bool
        stored.optionIDs = property.type == .select || property.type == .status ? Array(value.optionIDs.prefix(1)) : value.optionIDs
        stored.url = value.url
        stored.relatedPageUUIDs = value.related
    }

    /// A copy of a row, with what's written in it, right after it.
    @discardableResult
    public func duplicateRow(_ row: Page) -> Page? {
        guard let database = row.rowOf else { return nil }
        let copy = addRow(from: row, to: database)
        let others = database.liveRows.filter { $0.uuid != copy.uuid }
        if let index = others.firstIndex(where: { $0.uuid == row.uuid }) {
            moveRow(copy, before: index + 1 < others.count ? others[index + 1] : nil)
        }
        return copy
    }

    // MARK: Properties

    /// Puts a property before another (`nil` = last).
    public func moveProperty(_ property: PropertyDefinition, before next: PropertyDefinition?) {
        guard let database = property.database, next?.uuid != property.uuid else { return }
        let others = database.orderedProperties.filter { $0.uuid != property.uuid }
        let index = next.flatMap { target in others.firstIndex { $0.uuid == target.uuid } } ?? others.count
        let lower = index > 0 ? others[index - 1].sortKey : nil
        let upper = index < others.count ? others[index].sortKey : nil
        property.sortKey = (try? FractionalIndex.key(between: lower, and: upper)) ?? FractionalIndex.key(after: others.last?.sortKey)
        touch(database)
    }

    /// Puts a view before another (`nil` = last).
    public func moveView(_ view: ViewDefinition, before next: ViewDefinition?) {
        guard let database = view.database, next?.uuid != view.uuid else { return }
        let others = database.orderedViews.filter { $0.uuid != view.uuid }
        let index = next.flatMap { target in others.firstIndex { $0.uuid == target.uuid } } ?? others.count
        let lower = index > 0 ? others[index - 1].sortKey : nil
        let upper = index < others.count ? others[index].sortKey : nil
        view.sortKey = (try? FractionalIndex.key(between: lower, and: upper)) ?? FractionalIndex.key(after: others.last?.sortKey)
        touch(database)
    }

    @discardableResult
    public func duplicateView(_ view: ViewDefinition, name: String) -> ViewDefinition? {
        guard let database = view.database else { return nil }
        let copy = addView(name, type: view.type, to: database)
        copy.settings = view.settings
        let others = database.orderedViews.filter { $0.uuid != copy.uuid }
        if let index = others.firstIndex(where: { $0.uuid == view.uuid }), index + 1 < others.count { moveView(copy, before: others[index + 1]) }
        return copy
    }

    public func setNumberLook(_ look: NumberLook?, of property: PropertyDefinition) {
        guard property.type == .number else { return }
        var config = property.settings
        config.number = look
        property.settings = config
        property.database.map(touch)
    }

    /// The kinds a property can turn into, keeping what's written.
    public static let convertibleKinds: [PropertyType] = [.text, .number, .date, .status, .select, .multiSelect, .checkbox, .url]

    /// Turns a property into another kind, reading each value again: "20 €" becomes a number,
    /// repeated words become choices. What can't be read is left empty.
    public func convert(_ property: PropertyDefinition, to type: PropertyType, names: DatabaseNames = .english) {
        guard let database = property.database, type != property.type,
              Self.convertibleKinds.contains(type), Self.convertibleKinds.contains(property.type) else { return }
        let old = property.type
        var config = property.settings
        let choices: Set<PropertyType> = [.select, .status, .multiSelect]
        let rows = (database.rows ?? []).filter { !$0.isDeleted }
        let keepsOptions = choices.contains(old) && choices.contains(type)
        var shown: [(row: Page, value: CellValue)] = []
        for row in rows {
            let value = storedValue(of: property.uuid, in: row)
            guard !value.isEmpty(for: old) else { continue }
            if keepsOptions { shown.append((row, value)); continue }
            let words: String = switch old {
            case .number: type == .text ? value.number.map { config.text($0) } ?? "" : value.number.map(SheetNumber.plain) ?? ""
            case .date: value.date.map(Self.isoDay) ?? ""
            default: value.display(for: old, options: config.options)
            }
            shown.append((row, TablePlan.converted(words, to: type)))
        }
        if choices.contains(type), !keepsOptions {
            config.options = []
            if type == .status { config = .defaultStatus(notStarted: names.notStarted, inProgress: names.inProgress, done: names.done) }
            for name in shown.flatMap(\.value.optionIDs) where !config.options.contains(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
                config.options.append(PropertyOption(name: name, color: config.nextColor, group: type == .status ? .toDo : nil))
            }
        }
        if type == .status, keepsOptions {
            for index in config.options.indices where config.options[index].group == nil { config.options[index].group = .toDo }
        }
        if type != .number { config.number = nil }
        property.typeRaw = type.rawValue
        property.settings = config
        for (row, value) in shown {
            var value = value
            if choices.contains(type), !keepsOptions {
                value.optionIDs = value.optionIDs.compactMap { name in
                    config.options.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }?.id
                }
            }
            store(value, for: property, in: row)
        }
        // Checks that made sense for the old kind may not for the new one.
        for view in database.orderedViews {
            var settings = view.settings
            settings.filters.removeAll { $0.property == property.uuid && !FilterOperator.available(for: type).contains($0.op) }
            if let function = settings.calculation(for: property.uuid), !RollupFunction.available(for: type).contains(function) {
                settings.setCalculation(nil, for: property.uuid)
            }
            if !choices.contains(type), settings.tint == property.uuid { settings.tint = nil }
            if settings.groupBy == property.uuid, !DatabaseGrouping.canGroup(by: type) { settings.groupBy = nil }
            if settings != view.settings { view.settings = settings }
        }
        touch(database)
    }

    private static func isoDay(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // MARK: Tables in and out

    /// Adds a table's rows to a database. Its columns go to the properties of the same name,
    /// and the rest become new properties.
    @discardableResult
    public func add(_ plan: TablePlan, to database: Database, names: DatabaseNames = .english) -> [Page] {
        var homes: [(column: TablePlan.Column, property: PropertyDefinition, ids: [String: String])] = []
        for column in plan.columns {
            let same = database.orderedProperties.first {
                $0.name.compare(column.name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame && Self.convertibleKinds.contains($0.type)
            }
            let property = same ?? addProperty(column.name, type: column.type, to: database, names: names)
            var config = property.settings
            if same == nil {
                if column.type == .status { config.options = [] }
                config.number = column.number
            }
            var ids: [String: String] = [:]
            if [.select, .status, .multiSelect].contains(property.type) {
                let isStatus = property.type == .status
                let cells = plan.rows.map { TablePlan.converted($0[column.source], to: property.type).optionIDs }
                for name in column.options + cells.flatMap({ $0 }) where ids[name] == nil {
                    if let option = JotCell.option(named: name, in: config.options, isStatus: isStatus && same != nil) {
                        ids[name] = option.id
                    } else {
                        let group: StatusGroup? = isStatus ? Self.statusGroup(of: name) : nil
                        let color: OptionColor = isStatus ? (group == .done ? .green : group == .inProgress ? .blue : .gray) : config.nextColor
                        let option = PropertyOption(name: name, color: color, group: group)
                        config.options.append(option)
                        ids[name] = option.id
                    }
                }
            }
            property.settings = config
            homes.append((column, property, ids))
        }
        let items = plan.rows.map { cells -> (title: String, values: [UUID: CellValue]) in
            var values: [UUID: CellValue] = [:]
            for home in homes {
                let cell = cells[home.column.source]
                var value = home.property.type == home.column.type ? home.column.value(of: cell) : TablePlan.converted(cell, to: home.property.type)
                value.optionIDs = value.optionIDs.compactMap { home.ids[$0] }
                values[home.property.uuid] = value
            }
            return (cells[plan.titleSource].trimmingCharacters(in: .whitespacesAndNewlines), values)
        }
        return addRows(items, to: database)
    }

    private static func statusGroup(of name: String) -> StatusGroup {
        let groups: [StatusGroup] = [.toDo, .inProgress, .done]
        let stand = groups.map { PropertyOption(id: $0.rawValue, name: "\u{0}\($0.rawValue)", color: .gray, group: $0) }
        return JotCell.option(named: name, in: stand, isStatus: true)?.group ?? .toDo
    }

    /// A new database made from a table. Boards come along when something can group the rows.
    @discardableResult
    public func createDatabase(from plan: TablePlan, title: String, parent: Page? = nil, names: DatabaseNames = .english) -> Page {
        let page = createDatabase(title: title, parent: parent, names: names)
        if let database = page.database { fill(database, from: plan, names: names) }
        return page
    }

    /// Fills a database nothing was done with yet: its ready-made properties give way to the
    /// table's.
    @discardableResult
    public func fill(_ database: Database, from plan: TablePlan, names: DatabaseNames = .english) -> [Page] {
        if isUntouched(database) { clearProperties(of: database) }
        let rows = add(plan, to: database, names: names)
        settleBoards(of: database)
        return rows
    }

    public func clearProperties(of database: Database) {
        for property in database.orderedProperties { deleteProperty(property) }
    }

    /// Boards without columns take the first property that can make them; those that can't
    /// have any go.
    public func settleBoards(of database: Database) {
        let group = database.orderedProperties.first { $0.type == .status } ?? database.orderedProperties.first { $0.type == .select }
        for view in database.orderedViews where view.type == .board && view.settings.groupBy == nil {
            guard let group else { deleteView(view); continue }
            var config = view.settings
            config.groupBy = group.uuid
            view.settings = config
        }
    }

    /// Whether a database is still as it was made: no rows, and the properties it comes with.
    public func isUntouched(_ database: Database) -> Bool {
        (database.rows ?? []).allSatisfy(\.isDeleted) && database.orderedProperties.map(\.type) == [.status, .date]
            && database.orderedViews.map(\.type) == [.table, .board]
    }

    /// Rows and properties as a spreadsheet, prices and dates as such: for Excel, and for
    /// going on with them in a sheet.
    public func workbook(of database: Database, rows: [Page]? = nil, titleColumn: String = "Name", sheetName: String = "Sheet 1") -> Workbook {
        let properties = database.orderedProperties
        let looks = properties.map(\.settings)
        var sheet = Sheet(name: sheetName)
        for (column, name) in ([titleColumn] + properties.map(\.name)).enumerated() {
            sheet[CellAddress(column: column, row: 0)] = SheetCell(input: name, bold: true, fill: .blue)
        }
        for (index, row) in (rows ?? database.liveRows).prefix(Sheet.maxRows - 1).enumerated() {
            let place = index + 1
            if !row.title.isEmpty { sheet[CellAddress(column: 0, row: place)] = SheetCell(input: Self.typed(row.title)) }
            for (offset, property) in properties.enumerated() {
                let value = self.value(of: property, in: row)
                guard let cell = Self.cell(value, type: property.type, config: looks[offset]) else { continue }
                sheet[CellAddress(column: offset + 1, row: place)] = cell
            }
        }
        sheet.frozenRows = 1
        sheet.widths = ["A": 160]
        return Workbook(sheets: [sheet])
    }

    /// Words that would read as a formula stay words.
    private static func typed(_ text: String) -> String { text.hasPrefix("=") ? "'" + text : text }

    private static func cell(_ value: CellValue, type: PropertyType, config: PropertyConfig) -> SheetCell? {
        switch type {
        case .number:
            guard let number = value.number else { return nil }
            switch config.number?.style {
            case .currency: return SheetCell(input: SheetNumber.plain(number), format: .currency, decimals: config.number?.decimals, currency: config.number?.currency)
            case .percent: return SheetCell(input: SheetNumber.plain(number / 100), format: .percent)
            default: return SheetCell(input: SheetNumber.plain(number))
            }
        case .date: return value.date.map { SheetCell(input: isoDay($0), format: .date) }
        case .checkbox: return SheetCell(input: value.bool ? "TRUE" : "FALSE")
        case .formula, .rollup:
            if case .number(let number)? = value.result { return SheetCell(input: SheetNumber.plain(number)) }
        default: break
        }
        let text = value.display(for: type, options: config.options)
        return text.isEmpty ? nil : SheetCell(input: typed(text))
    }

    /// The database called `name`, as spreadsheet formulas read it. Its rows' names come
    /// first, under the database's word for them.
    public func sheetTable(named name: String, titleColumn: String = "Name") -> SheetTable? {
        func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces) }
        guard let database = databasePages().first(where: { fold($0.title) == fold(name) })?.database else { return nil }
        return sheetTable(of: database, titleColumn: titleColumn)
    }

    public func sheetTable(of database: Database, titleColumn: String = "Name") -> SheetTable {
        let properties = database.orderedProperties
        let options = properties.map(\.settings.options)
        let rows = database.liveRows.map { row -> [SheetValue] in
            [.text(row.title)] + properties.enumerated().map { index, property in
                let value = self.value(of: property, in: row)
                switch property.type {
                case .number, .uniqueID: return value.number.map(SheetValue.number) ?? .empty
                case .checkbox: return .bool(value.bool)
                case .date, .createdTime, .editedTime: return value.date.map { .text(Self.isoDay($0)) } ?? .empty
                case .formula, .rollup:
                    if case .number(let number)? = value.result { return .number(number) }
                    fallthrough
                default:
                    let text = value.display(for: property.type, options: options[index])
                    return text.isEmpty ? .empty : .text(text)
                }
            }
        }
        return SheetTable(columns: [titleColumn] + properties.map(\.name), rows: rows)
    }

    /// Whether any of the row's words has `text`, whatever its capitals and accents.
    public func row(_ row: Page, contains text: String, properties: [PropertyDefinition]) -> Bool {
        func has(_ words: String) -> Bool { words.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        return has(row.title) || properties.contains { property in
            has(value(of: property, in: row).display(for: property.type, options: property.settings.options))
        }
    }
}
