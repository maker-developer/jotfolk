import Foundation
import SwiftData
import JotfolkCore

// Databases: a page of kind `.database` hosts a Database with properties and views; each row
// is a page of kind `.row` with property values and its own blocks.

extension Database {
    public var orderedProperties: [PropertyDefinition] {
        (properties ?? []).filter { !$0.isDeleted }
            .sorted { ($0.sortKey, $0.uuid.uuidString) < ($1.sortKey, $1.uuid.uuidString) }
    }

    public var orderedViews: [ViewDefinition] {
        (views ?? []).filter { !$0.isDeleted }
            .sorted { ($0.sortKey, $0.uuid.uuidString) < ($1.sortKey, $1.uuid.uuidString) }
    }

    /// Rows outside the trash, in their manual order.
    public var liveRows: [Page] {
        (rows ?? []).filter { $0.trashedAt == nil && !$0.isDeleted }.sorted(by: Page.siblingOrder)
    }

    public func property(_ id: UUID) -> PropertyDefinition? {
        orderedProperties.first { $0.uuid == id }
    }
}

extension PropertyDefinition {
    public var settings: PropertyConfig {
        get { PropertyConfig.decode(config) }
        set { config = newValue.encoded() }
    }
}

extension ViewDefinition {
    public var settings: ViewConfig {
        get { ViewConfig.decode(config) }
        set { config = newValue.encoded() }
    }
}

/// Names a new database starts with, in the app's language.
public struct DatabaseNames: Sendable {
    public var status: String
    public var notStarted: String
    public var inProgress: String
    public var done: String
    public var date: String
    public var table: String
    public var board: String

    public init(status: String, notStarted: String, inProgress: String, done: String, date: String, table: String, board: String) {
        self.status = status
        self.notStarted = notStarted
        self.inProgress = inProgress
        self.done = done
        self.date = date
        self.table = table
        self.board = board
    }

    public static let english = DatabaseNames(
        status: "Status", notStarted: "Not started", inProgress: "In progress", done: "Done",
        date: "Date", table: "Table", board: "Board"
    )
}

extension PageRepository {
    // MARK: Databases

    /// Creates a database page under `parent`, with Status and Date properties and a table and
    /// a board view.
    @discardableResult
    public func createDatabase(title: String = "", parent: Page?, names: DatabaseNames = .english) -> Page {
        // The Glyphfolk "layout-list" icon, so databases look different from documents.
        let page = createPage(title: title, icon: "layout-list", parent: parent, kind: .database)
        let database = Database()
        context.insert(database)
        page.database = database
        let status = addProperty(names.status, type: .status, to: database, names: names)
        addProperty(names.date, type: .date, to: database, names: names)
        addView(names.table, type: .table, to: database)
        let board = addView(names.board, type: .board, to: database)
        var config = board.settings
        config.groupBy = status.uuid
        board.settings = config
        return page
    }

    /// Inserts a database (a new page under `page`) into it, after `previous`.
    @discardableResult
    public func insertDatabase(in page: Page, after previous: Block?, names: DatabaseNames = .english) -> (block: Block, database: Page) {
        let database = createDatabase(parent: page, names: names)
        let block = insertBlock(in: page, after: previous, type: .databaseEmbed, indent: previous?.indent ?? 0)
        block.linkedPageID = database.uuid
        return (block, database)
    }

    // MARK: Properties

    @discardableResult
    public func addProperty(_ name: String, type: PropertyType, to database: Database, names: DatabaseNames = .english) -> PropertyDefinition {
        let property = PropertyDefinition(name: name, type: type, sortKey: FractionalIndex.key(after: database.orderedProperties.last?.sortKey))
        if type == .status {
            property.settings = .defaultStatus(notStarted: names.notStarted, inProgress: names.inProgress, done: names.done)
        }
        context.insert(property)
        property.database = database
        touch(database)
        return property
    }

    public func renameProperty(_ property: PropertyDefinition, to name: String) {
        property.name = name
        property.database.map(touch)
    }

    /// Deletes a property, its values and every filter, sort or grouping that used it.
    public func deleteProperty(_ property: PropertyDefinition) {
        guard let database = property.database else { return }
        let id = property.uuid
        for row in database.rows ?? [] {
            for value in row.propertyValues ?? [] where value.propertyUUID == id {
                value.row = nil
                context.delete(value)
            }
        }
        for view in database.orderedViews {
            var config = view.settings
            config.forget(id)
            view.settings = config
        }
        property.database = nil
        context.delete(property)
        touch(database)
    }

    /// Adds a choice to a select, multi-select or status property.
    @discardableResult
    public func addOption(_ name: String, to property: PropertyDefinition) -> PropertyOption {
        var config = property.settings
        if let existing = config.options.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            return existing
        }
        let option = PropertyOption(name: name, color: config.nextColor, group: property.type == .status ? .toDo : nil)
        config.options.append(option)
        property.settings = config
        property.database.map(touch)
        return option
    }

    public func updateOption(_ option: PropertyOption, in property: PropertyDefinition) {
        var config = property.settings
        guard let index = config.options.firstIndex(where: { $0.id == option.id }) else { return }
        config.options[index] = option
        property.settings = config
        property.database.map(touch)
    }

    /// Removes a choice and takes it off every row.
    public func deleteOption(_ option: PropertyOption, from property: PropertyDefinition) {
        var config = property.settings
        config.options.removeAll { $0.id == option.id }
        property.settings = config
        for row in property.database?.rows ?? [] {
            for value in row.propertyValues ?? [] where value.propertyUUID == property.uuid {
                value.optionIDs.removeAll { $0 == option.id }
            }
        }
        property.database.map(touch)
    }

    // MARK: Rows

    /// Adds a row at the end of a database.
    @discardableResult
    public func addRow(to database: Database, title: String = "", values: [UUID: CellValue] = [:]) -> Page {
        let row = Page(title: title, kind: .row, sortKey: FractionalIndex.key(after: database.liveRows.last?.sortKey))
        context.insert(row)
        row.rowOf = database
        for (id, value) in values {
            if let property = database.property(id) {
                setValue(value, for: property, in: row)
            }
        }
        touch(database)
        return row
    }

    /// A row's value for a property, or for its title with `DatabaseField.title`.
    public func value(of id: UUID, in row: Page) -> CellValue {
        if id == DatabaseField.title { return CellValue(text: row.title) }
        guard let stored = (row.propertyValues ?? []).first(where: { $0.propertyUUID == id && !$0.isDeleted }) else {
            return CellValue()
        }
        return CellValue(
            text: stored.text, number: stored.number, date: stored.date, bool: stored.bool,
            optionIDs: stored.optionIDs, url: stored.url
        )
    }

    public func setValue(_ value: CellValue, for property: PropertyDefinition, in row: Page) {
        let stored: PropertyValue
        if let existing = (row.propertyValues ?? []).first(where: { $0.propertyUUID == property.uuid && !$0.isDeleted }) {
            stored = existing
        } else {
            stored = PropertyValue(propertyUUID: property.uuid)
            context.insert(stored)
            stored.row = row
        }
        stored.text = value.text
        stored.number = value.number
        stored.date = value.date
        stored.bool = value.bool
        stored.optionIDs = property.type == .select || property.type == .status
            ? Array(value.optionIDs.prefix(1)) : value.optionIDs
        stored.url = value.url
        stored.updatedAt = .now
        row.updatedAt = .now
        row.rowOf.map(touch)
    }

    /// Moves a row to the trash (restore it from there).
    public func deleteRow(_ row: Page) {
        row.trashedAt = .now
        row.rowOf.map(touch)
    }

    /// Puts a row before `next` (`nil` = at the end), for drag and drop.
    public func moveRow(_ row: Page, before next: Page?) {
        guard let database = row.rowOf else { return }
        let others = database.liveRows.filter { $0.uuid != row.uuid }
        let index = next.flatMap { target in others.firstIndex { $0.uuid == target.uuid } } ?? others.count
        let lower = index > 0 ? others[index - 1].sortKey : nil
        let upper = index < others.count ? others[index].sortKey : nil
        row.sortKey = (try? FractionalIndex.key(between: lower, and: upper)) ?? FractionalIndex.key(after: others.last?.sortKey)
        touch(database)
    }

    // MARK: Views

    @discardableResult
    public func addView(_ name: String, type: DatabaseViewType, to database: Database) -> ViewDefinition {
        let view = ViewDefinition(name: name, type: type, sortKey: FractionalIndex.key(after: database.orderedViews.last?.sortKey))
        context.insert(view)
        view.database = database
        if type == .board {
            var config = view.settings
            config.groupBy = database.orderedProperties.first { $0.type == .status || $0.type == .select }?.uuid
            view.settings = config
        }
        touch(database)
        return view
    }

    public func renameView(_ view: ViewDefinition, to name: String) {
        view.name = name
        view.database.map(touch)
    }

    public func setSettings(_ config: ViewConfig, of view: ViewDefinition) {
        view.settings = config
        view.database.map(touch)
    }

    /// Deletes a view; the last one stays.
    public func deleteView(_ view: ViewDefinition) {
        guard let database = view.database, database.orderedViews.count > 1 else { return }
        view.database = nil
        context.delete(view)
        touch(database)
    }

    /// The rows a view shows: filtered, then sorted (manual order when it has no sorts).
    public func rows(of database: Database, in view: ViewDefinition?) -> [Page] {
        let rows = database.liveRows
        guard let view else { return rows }
        let config = view.settings
        let properties = Dictionary(database.orderedProperties.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        func type(of id: UUID) -> PropertyType? { id == DatabaseField.title ? nil : properties[id]?.type }
        func known(_ id: UUID) -> Bool { id == DatabaseField.title || properties[id] != nil }

        let filters = config.filters.filter { known($0.property) }
        var shown = rows.filter { row in
            filters.allSatisfy { $0.matches(value(of: $0.property, in: row), type: type(of: $0.property)) }
        }
        let sorts = config.sorts.filter { known($0.property) }
        guard !sorts.isEmpty else { return shown }
        let position = Dictionary(rows.enumerated().map { ($1.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        shown.sort { a, b in
            for sort in sorts {
                let kind = type(of: sort.property)
                let left = value(of: sort.property, in: a)
                let right = value(of: sort.property, in: b)
                // Blanks go last either way.
                let leftEmpty = left.isEmpty(for: kind), rightEmpty = right.isEmpty(for: kind)
                if leftEmpty != rightEmpty, kind != .checkbox { return rightEmpty }
                let options = properties[sort.property]?.settings.options ?? []
                let order = CellValue.compare(left, right, type: kind, options: options)
                if order != .orderedSame {
                    return sort.ascending ? order == .orderedAscending : order == .orderedDescending
                }
            }
            return (position[a.uuid] ?? 0) < (position[b.uuid] ?? 0)
        }
        return shown
    }

    /// Board columns: one per option of the grouping property, then rows without one.
    public func groups(of rows: [Page], by property: PropertyDefinition) -> [(option: PropertyOption?, rows: [Page])] {
        let options = property.settings.options
        var buckets: [String: [Page]] = [:]
        var none: [Page] = []
        for row in rows {
            if let id = value(of: property.uuid, in: row).optionIDs.first, options.contains(where: { $0.id == id }) {
                buckets[id, default: []].append(row)
            } else {
                none.append(row)
            }
        }
        var result: [(option: PropertyOption?, rows: [Page])] = options.map { ($0, buckets[$0.id] ?? []) }
        result.insert((nil, none), at: 0)
        return result
    }

    /// The database's rows as a table (title, then each property), for export.
    public func tableContent(of database: Database, titleColumn: String = "Name") -> TableContent {
        let properties = Array(database.orderedProperties.filter { $0.type != .relation }.prefix(TableContent.maxColumns - 1))
        var rows = [[titleColumn] + properties.map(\.name)]
        for row in database.liveRows.prefix(TableContent.maxRows - 1) {
            rows.append([row.title] + properties.map { value(of: $0.uuid, in: row).display(for: $0.type, options: $0.settings.options) })
        }
        return TableContent(rows: rows)
    }

    /// The database's rows and properties as text, for Jot and search.
    public func outline(of database: Database, limit: Int = 50) -> String {
        let properties = database.orderedProperties
        var lines: [String] = []
        for row in database.liveRows.prefix(limit) {
            var parts = [row.title.isEmpty ? "Untitled" : row.title]
            for property in properties {
                let text = value(of: property.uuid, in: row).display(for: property.type, options: property.settings.options)
                if !text.isEmpty { parts.append("\(property.name): \(text)") }
            }
            lines.append("- " + parts.joined(separator: " · "))
        }
        return lines.joined(separator: "\n")
    }

    private func touch(_ database: Database) {
        database.hostPage?.updatedAt = .now
    }
}
