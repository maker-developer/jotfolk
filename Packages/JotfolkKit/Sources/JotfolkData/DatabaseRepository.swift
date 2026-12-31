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
        (rows ?? []).filter { $0.trashedAt == nil && !$0.isDeleted && !$0.isTemplate }.sorted(by: Page.siblingOrder)
    }

    /// The row templates "New" can start from: rows marked as templates, never shown as rows.
    public var templates: [Page] {
        (rows ?? []).filter { $0.trashedAt == nil && !$0.isDeleted && $0.isTemplate }.sorted(by: Page.siblingOrder)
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
    /// What the column of the rows' titles is called.
    public var title: String

    public init(status: String, notStarted: String, inProgress: String, done: String, date: String, table: String, board: String, title: String = "Name") {
        self.status = status
        self.notStarted = notStarted
        self.inProgress = inProgress
        self.done = done
        self.date = date
        self.table = table
        self.board = board
        self.title = title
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
        if type == .uniqueID {
            // Existing rows are numbered in the order they were made.
            let rows = (database.rows ?? []).filter { !$0.isDeleted && !$0.isTemplate }
                .sorted { ($0.createdAt, $0.sortKey) < ($1.createdAt, $1.sortKey) }
            for (index, row) in rows.enumerated() {
                store(CellValue(number: Double(index + 1)), for: property, in: row)
            }
        }
        touch(database)
        return property
    }

    /// Adds a relation to the rows of another database (or of this one).
    @discardableResult
    public func addRelation(_ name: String, to database: Database, target: Page) -> PropertyDefinition {
        let property = addProperty(name, type: .relation, to: database)
        var config = property.settings
        config.relationTarget = target.uuid
        property.settings = config
        return property
    }

    /// Renames a property, and the formulas of its database that read it by name.
    public func renameProperty(_ property: PropertyDefinition, to name: String) {
        let old = property.name
        property.name = name
        for formula in property.database?.orderedProperties ?? [] where formula.type == .formula {
            var config = formula.settings
            if let source = config.formula {
                let renamed = Formula.renaming(source, property: old, to: name)
                if renamed != source {
                    config.formula = renamed
                    formula.settings = config
                }
            }
        }
        property.database.map(touch)
    }

    public func setFormula(_ source: String, of property: PropertyDefinition) {
        var config = property.settings
        guard config.formula != source else { return }
        config.formula = source
        property.settings = config
        property.database.map(touch)
    }

    public func setRollup(_ rollup: RollupConfig?, of property: PropertyDefinition) {
        var config = property.settings
        guard config.rollup != rollup else { return }
        config.rollup = rollup
        property.settings = config
        property.database.map(touch)
    }

    public func setIDPrefix(_ prefix: String, of property: PropertyDefinition) {
        var config = property.settings
        let cleaned = prefix.trimmingCharacters(in: .whitespaces).uppercased()
        config.idPrefix = cleaned.isEmpty ? nil : cleaned
        property.settings = config
        property.database.map(touch)
    }

    public func setRelationTarget(_ target: Page, of property: PropertyDefinition) {
        var config = property.settings
        guard config.relationTarget != target.uuid else { return }
        config.relationTarget = target.uuid
        property.settings = config
        // Rows of the old target don't belong to the new one.
        for row in property.database?.rows ?? [] {
            for value in row.propertyValues ?? [] where value.propertyUUID == property.uuid {
                value.relatedPageUUIDs = []
                value.updatedAt = .now
            }
        }
        property.database.map(touch)
    }

    /// Every database a relation can point to, by title.
    public func databasePages() -> [Page] {
        livePages().filter { $0.kind == .database && $0.database != nil }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// The database a relation points to.
    public func relationTarget(of property: PropertyDefinition) -> Database? {
        property.settings.relationTarget.flatMap { page(with: $0) }.flatMap { $0.trashedAt == nil ? $0.database : nil }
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

    /// Rows of every database given to `person` (an account id) that have a date and aren't
    /// done, soonest first. The date is the database's first date property; "done" is a status
    /// in the done group. Rows of trashed databases are left out.
    public func assignedRows(to person: String) -> [AssignedRow] {
        let type = PropertyType.person.rawValue
        let properties = (try? context.fetch(FetchDescriptor<PropertyDefinition>(predicate: #Predicate { $0.typeRaw == type }))) ?? []
        let id = People.id(person)
        var seen: Set<UUID> = []
        var found: [AssignedRow] = []
        for property in properties {
            guard let database = property.database, database.orderedProperties.contains(where: { $0.uuid == property.uuid }),
                  let host = database.hostPage, !host.isTrashed,
                  let dates = database.orderedProperties.first(where: { $0.type == .date }) else { continue }
            let status = database.orderedProperties.first { $0.type == .status }
            for row in database.liveRows where !seen.contains(row.uuid) {
                guard value(of: property.uuid, in: row).optionIDs.contains(id),
                      let date = value(of: dates.uuid, in: row).date else { continue }
                if let status, let option = status.settings.option(value(of: status.uuid, in: row).optionIDs.first),
                   option.group == .done { continue }
                seen.insert(row.uuid)
                found.append(AssignedRow(row: row, database: host, date: date))
            }
        }
        return found.sorted { ($0.date, $0.row.title) < ($1.date, $1.row.title) }
    }

    /// Adds people to a person property's choices (account id and name), or renames the ones
    /// it already has. Nothing is saved when nothing changed.
    public func addPeople(_ people: [(id: String, name: String)], to property: PropertyDefinition) {
        var config = property.settings
        guard People.merge(people, into: &config) else { return }
        property.settings = config
        property.database.map(touch)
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
        for property in database.orderedProperties where property.type == .uniqueID {
            let taken = (database.rows ?? []).compactMap { other in
                other === row || other.isTemplate ? nil : (other.propertyValues ?? []).first { $0.propertyUUID == property.uuid && !$0.isDeleted }?.number
            }
            store(CellValue(number: (taken.max() ?? 0) + 1), for: property, in: row)
        }
        for (id, value) in values {
            if let property = database.property(id) {
                setValue(value, for: property, in: row)
            }
        }
        touch(database)
        return row
    }

    // MARK: Templates

    /// Adds a row template: a row that isn't shown, whose title, values, icon and blocks new
    /// rows can start from.
    @discardableResult
    public func addTemplate(to database: Database, title: String = "") -> Page {
        let template = Page(title: title, kind: .row, sortKey: FractionalIndex.key(after: database.templates.last?.sortKey))
        template.isTemplate = true
        context.insert(template)
        template.rowOf = database
        touch(database)
        return template
    }

    /// A new row made from a template: its title, icon, values (not worked-out ones or IDs) and
    /// blocks, then `values` on top.
    @discardableResult
    public func addRow(from template: Page, to database: Database, values: [UUID: CellValue] = [:]) -> Page {
        var all: [UUID: CellValue] = [:]
        for property in database.orderedProperties where !property.type.isComputed && property.type != .uniqueID {
            let value = storedValue(of: property.uuid, in: template)
            if !value.isEmpty(for: property.type) || property.type == .relation && !value.related.isEmpty {
                all[property.uuid] = value
            }
        }
        all.merge(values) { _, new in new }
        let row = addRow(to: database, title: template.title, values: all)
        row.icon = template.icon
        row.pageStyle = template.pageStyle
        copyBlocks(template.orderedBlocks, into: row, after: nil)
        return row
    }

    /// A copy of a template, right after it.
    @discardableResult
    public func duplicateTemplate(_ template: Page) -> Page? {
        guard let database = template.rowOf else { return nil }
        let copy = addRow(from: template, to: database)
        copy.isTemplate = true
        let others = database.templates.filter { $0.uuid != copy.uuid }
        if let index = others.firstIndex(where: { $0.uuid == template.uuid }) {
            let upper = index + 1 < others.count ? others[index + 1].sortKey : nil
            if let key = try? FractionalIndex.key(between: template.sortKey, and: upper) { copy.sortKey = key }
        }
        return copy
    }

    /// A row's value for a property, or for its title with `DatabaseField.title`. Formulas,
    /// rollups, relations, dates of the row and IDs are worked out here.
    public func value(of id: UUID, in row: Page) -> CellValue {
        if id == DatabaseField.title { return CellValue(text: row.title) }
        if let property = row.rowOf?.property(id) { return value(of: property, in: row) }
        return storedValue(of: id, in: row)
    }

    /// The same for a property already at hand, without looking it up: for tables of many rows.
    public func value(of property: PropertyDefinition, in row: Page) -> CellValue {
        guard property.type.isComputed || property.type == .relation else { return storedValue(of: property.uuid, in: row) }
        var visiting: Set<String> = []
        return computed(property, in: row, visiting: &visiting)
    }

    /// Works out a formula for a row before it's saved, for the formula editor.
    public func evaluateFormula(_ source: String, in row: Page, for property: PropertyDefinition? = nil) -> FormulaValue {
        guard let database = row.rowOf else { return .empty }
        var visiting: Set<String> = property.map { ["\($0.uuid)|\(row.uuid)"] } ?? []
        return formula(source, in: row, database: database, visiting: &visiting)
    }

    public func storedValue(of id: UUID, in row: Page) -> CellValue {
        guard let stored = (row.propertyValues ?? []).first(where: { $0.propertyUUID == id && !$0.isDeleted }) else {
            return CellValue()
        }
        return CellValue(
            text: stored.text, number: stored.number, date: stored.date, dateEnd: stored.dateEnd, bool: stored.bool,
            optionIDs: stored.optionIDs, url: stored.url, related: stored.relatedPageUUIDs
        )
    }

    private func computed(_ property: PropertyDefinition, in row: Page, visiting: inout Set<String>) -> CellValue {
        let config = property.settings
        switch property.type {
        case .createdTime:
            return CellValue(date: row.createdAt)
        case .editedTime:
            return CellValue(date: row.updatedAt)
        case .uniqueID:
            var value = storedValue(of: property.uuid, in: row)
            if let number = value.number {
                let digits = String(Int(number))
                value.text = config.idPrefix.map { "\($0)-\(digits)" } ?? digits
            }
            return value
        case .relation:
            let stored = storedValue(of: property.uuid, in: row)
            let rows = relatedRows(stored.related, of: property)
            let titles = rows.map(\.title)
            return CellValue(
                text: titles.filter { !$0.isEmpty }.joined(separator: ", "),
                related: rows.map(\.uuid),
                result: .list(titles.map(FormulaValue.text))
            )
        case .formula:
            let key = "\(property.uuid)|\(row.uuid)"
            guard visiting.count < 40, visiting.insert(key).inserted else {
                return CellValue.computed(.error(.circular(property.name)))
            }
            defer { visiting.remove(key) }
            guard let database = row.rowOf else { return CellValue() }
            return CellValue.computed(formula(config.formula ?? "", in: row, database: database, visiting: &visiting))
        case .rollup:
            let key = "\(property.uuid)|\(row.uuid)"
            guard visiting.count < 40, visiting.insert(key).inserted else {
                return CellValue.computed(.error(.circular(property.name)))
            }
            defer { visiting.remove(key) }
            guard let rollup = config.rollup, let relation = row.rowOf?.property(rollup.relation), relation.type == .relation else {
                return CellValue()
            }
            let related = relatedRows(storedValue(of: relation.uuid, in: row).related, of: relation)
            let target = relationTarget(of: relation)
            let targetProperty = rollup.property == DatabaseField.title ? nil : target?.property(rollup.property)
            if rollup.property != DatabaseField.title, targetProperty == nil { return CellValue() }
            let values = related.map { other -> CellValue in
                guard let targetProperty else { return CellValue(text: other.title) }
                if targetProperty.type.isComputed || targetProperty.type == .relation {
                    return computed(targetProperty, in: other, visiting: &visiting)
                }
                return storedValue(of: targetProperty.uuid, in: other)
            }
            let result = Rollup.compute(rollup.function, values: values, type: targetProperty?.type, options: targetProperty?.settings.options ?? [])
            var value = CellValue.computed(result)
            if rollup.function.isPercent, let number = result.number {
                value.text = (number / 100).formatted(.percent.precision(.fractionLength(0...1)))
            }
            return value
        default:
            return storedValue(of: property.uuid, in: row)
        }
    }

    /// The live rows a relation's ids point to, in the order they were picked.
    private func relatedRows(_ ids: [UUID], of property: PropertyDefinition) -> [Page] {
        guard !ids.isEmpty, let target = relationTarget(of: property) else { return [] }
        let rows = Dictionary(target.liveRows.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.compactMap { rows[$0] }
    }

    private func formula(_ source: String, in row: Page, database: Database, visiting: inout Set<String>) -> FormulaValue {
        let node: FormulaNode
        switch Formula.parse(source) {
        case .success(let parsed): node = parsed
        case .failure(.empty): return .empty
        case .failure(let error): return .error(error)
        }
        let properties = database.orderedProperties
        var values: [String: FormulaValue] = [:]
        // Only the properties the formula reads are worked out.
        for name in node.properties {
            if let property = properties.first(where: { $0.name == name }) {
                let value = property.type.isComputed || property.type == .relation
                    ? computed(property, in: row, visiting: &visiting)
                    : storedValue(of: property.uuid, in: row)
                values[name] = value.formulaValue(for: property.type, options: property.settings.options)
            } else if Self.titleNames.contains(name.lowercased()) {
                values[name] = .text(row.title)
            }
        }
        let read = values
        let context = FormulaContext { read[$0] }
        return Formula.evaluate(node, in: context)
    }

    /// What `prop()` calls a row's title when no property has that name.
    private static let titleNames: Set<String> = ["name", "nombre", "title", "título", "titulo"]

    public func setValue(_ value: CellValue, for property: PropertyDefinition, in row: Page) {
        guard !property.type.isComputed else { return }
        store(value, for: property, in: row)
    }

    func store(_ value: CellValue, for property: PropertyDefinition, in row: Page) {
        let stored: PropertyValue
        if let existing = (row.propertyValues ?? []).first(where: { $0.propertyUUID == property.uuid && !$0.isDeleted }) {
            stored = existing
        } else {
            stored = PropertyValue(propertyUUID: property.uuid)
            context.insert(stored)
            stored.row = row
        }
        // Relations and IDs keep only their ids and number; their words are worked out.
        stored.text = property.type == .relation || property.type == .uniqueID ? "" : value.text
        stored.number = value.number
        stored.date = value.date
        // A range ends no earlier than it starts, and only dates have one.
        stored.dateEnd = property.type == .date ? value.dateEnd.flatMap { end in value.date.map { max(end, $0) } } : nil
        stored.bool = value.bool
        stored.optionIDs = property.type == .select || property.type == .status
            ? Array(value.optionIDs.prefix(1)) : value.optionIDs
        stored.url = value.url
        stored.relatedPageUUIDs = value.related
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
        if type == .board || type == .chart {
            var config = view.settings
            config.groupBy = database.orderedProperties.first { $0.type == .status || $0.type == .select }?.uuid
            view.settings = config
        }
        if type == .form {
            // A new form asks for the name and every property a person can answer, except
            // the row's status, which is the team's to set.
            var config = view.settings
            config.hidden = database.orderedProperties
                .filter { !DatabaseForm.asks($0.type) || DatabaseForm.hiddenByDefault($0.type) }
                .map(\.uuid)
            config.formRequired = [DatabaseField.title]
            view.settings = config
        }
        touch(database)
        return view
    }

    /// The questions a form asks, in the database's order: properties it can ask and doesn't
    /// hide. The title (the first question) isn't among them.
    public func formQuestions(of view: ViewDefinition, in database: Database) -> [PropertyDefinition] {
        let hidden = Set(view.settings.hidden)
        return database.orderedProperties.filter { DatabaseForm.asks($0.type) && !hidden.contains($0.uuid) }
    }

    public func view(with uuid: UUID) -> ViewDefinition? {
        var descriptor = FetchDescriptor<ViewDefinition>(predicate: #Predicate { $0.uuid == uuid })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// What a form asks, as its public link shows it: the first question for the title, then
    /// each question with its choices.
    public func publicQuestions(of view: ViewDefinition, in database: Database) -> [PublicForm.Question] {
        let config = view.settings
        let required = Set(config.formRequired ?? [])
        let titleName = config.formTitleQuestion.flatMap { $0.isEmpty ? nil : $0 }
        var questions = [PublicForm.Question(
            id: PublicForm.titleID,
            name: titleName ?? "",
            kind: .text,
            isRequired: required.contains(DatabaseField.title)
        )]
        for property in formQuestions(of: view, in: database) {
            guard let kind = PublicForm.kind(for: property.type) else { continue }
            questions.append(PublicForm.Question(
                id: property.uuid.uuidString,
                name: property.name,
                kind: kind,
                isRequired: required.contains(property.uuid),
                options: property.settings.options.map { ($0.id, $0.name) }
            ))
        }
        return questions
    }

    /// Makes the row of an answer sent from a form's public link. The row takes the answer's
    /// id, so an answer two devices both fetched becomes one row, not two. `nil` when the row
    /// is already here.
    @discardableResult
    public func importFormAnswer(_ id: UUID, answers: JSONValue, view: ViewDefinition, calendar: Calendar = .current) -> Page? {
        guard page(with: id) == nil, let database = view.database else { return nil }
        let questions = publicQuestions(of: view, in: database)
        let (title, values) = PublicForm.row(from: answers, questions: questions, calendar: calendar)
        let row = submitForm(view, to: database, title: title, values: values)
        row.uuid = id
        return row
    }

    /// Adds the row a form's answers make: its title, and the values of the questions the
    /// form asks (anything else given is left out).
    @discardableResult
    public func submitForm(_ view: ViewDefinition, to database: Database, title: String, values: [UUID: CellValue]) -> Page {
        let asked = Set(formQuestions(of: view, in: database).map(\.uuid))
        let kept = values.filter { asked.contains($0.key) }
        return addRow(to: database, title: title.trimmingCharacters(in: .whitespacesAndNewlines), values: kept)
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

        func value(_ id: UUID, _ row: Page) -> CellValue {
            properties[id].map { self.value(of: $0, in: row) } ?? CellValue(text: row.title)
        }
        let shown = config.filterCount == 0 ? rows : rows.filter { row in
            config.passes(value: { value($0, row) }, type: { known($0) ? .some(type(of: $0)) : nil })
        }
        let sorts = config.sorts.filter { known($0.property) }
        guard !sorts.isEmpty else { return shown }
        // Each row's values are read once, not at every comparison.
        let kinds = sorts.map { type(of: $0.property) }
        let options = sorts.map { properties[$0.property]?.settings.options ?? [] }
        let keyed = shown.enumerated().map { place, row in (place: place, row: row, values: sorts.map { value($0.property, row) }) }
        return keyed.sorted { a, b in
            for (index, sort) in sorts.enumerated() {
                let left = a.values[index], right = b.values[index], kind = kinds[index]
                // Blanks go last either way.
                let leftEmpty = left.isEmpty(for: kind), rightEmpty = right.isEmpty(for: kind)
                if leftEmpty != rightEmpty, kind != .checkbox { return rightEmpty }
                let order = CellValue.compare(left, right, type: kind, options: options[index])
                if order != .orderedSame {
                    return sort.ascending ? order == .orderedAscending : order == .orderedDescending
                }
            }
            return a.place < b.place
        }.map(\.row)
    }

    /// Board columns: one per option of the grouping property, then rows without one.
    public func groups(of rows: [Page], by property: PropertyDefinition) -> [(option: PropertyOption?, rows: [Page])] {
        let options = property.settings.options
        var buckets: [String: [Page]] = [:]
        var none: [Page] = []
        for row in rows {
            if let id = value(of: property, in: row).optionIDs.first, options.contains(where: { $0.id == id }) {
                buckets[id, default: []].append(row)
            } else {
                none.append(row)
            }
        }
        var result: [(option: PropertyOption?, rows: [Page])] = options.map { ($0, buckets[$0.id] ?? []) }
        result.insert((nil, none), at: 0)
        return result
    }

    /// Table and list groups: rows split by a status, select, checkbox or date property, in
    /// the order the groups show (see `DatabaseGrouping.ordered`).
    public func grouped(_ rows: [Page], by property: PropertyDefinition, dates: DateGrouping) -> [(key: GroupKey, rows: [Page])] {
        let options = property.settings.options
        let known = Set(options.map(\.id))
        var buckets: [GroupKey: [Page]] = [:]
        for row in rows {
            var key = DatabaseGrouping.key(of: value(of: property, in: row), type: property.type, dates: dates)
            if case .option(let id) = key, !known.contains(id) { key = .none }
            buckets[key, default: []].append(row)
        }
        return DatabaseGrouping.ordered(Set(buckets.keys), type: property.type, options: options)
            .map { ($0, buckets[$0] ?? []) }
    }

    /// A column's footer: `function` over the rows' values of a property (`DatabaseField.title`
    /// for the titles). Shares come out of 100.
    public func calculate(_ function: RollupFunction, of id: UUID, in rows: [Page], database: Database) -> FormulaValue {
        let property = id == DatabaseField.title ? nil : database.property(id)
        if id != DatabaseField.title, property == nil { return .empty }
        let values = rows.map { row in property == nil ? CellValue(text: row.title) : value(of: property!, in: row) }
        return Rollup.compute(function, values: values, type: property?.type, options: property?.settings.options ?? [])
    }

    /// Where a row sits on a timeline: from its `start` date to `end`'s date, or to the end
    /// of `start`'s range when `end` is `nil`.
    public func span(of row: Page, start: PropertyDefinition, end: PropertyDefinition?) -> TimelineSpan? {
        let first = value(of: start.uuid, in: row)
        let last = end.map { value(of: $0.uuid, in: row).date } ?? first.dateEnd
        return TimelineSpan(start: first.date, end: last)
    }

    /// Moves a row on a timeline: writes the span's start and end back where they came from.
    /// A one-day span on a single date property clears its end.
    public func setSpan(_ span: TimelineSpan, of row: Page, start: PropertyDefinition, end: PropertyDefinition?) {
        var first = value(of: start.uuid, in: row)
        first.date = span.start
        if let end {
            setValue(first, for: start, in: row)
            var last = value(of: end.uuid, in: row)
            last.date = span.end
            setValue(last, for: end, in: row)
        } else {
            first.dateEnd = span.end > span.start ? span.end : nil
            setValue(first, for: start, in: row)
        }
    }

    /// The database's rows as a table (title, then each property), for export.
    public func tableContent(of database: Database, titleColumn: String = "Name") -> TableContent {
        let properties = Array(database.orderedProperties.prefix(TableContent.maxColumns - 1))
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

    func touch(_ database: Database) {
        database.hostPage?.updatedAt = .now
    }
}

/// A row given to someone, with its database and its date.
public struct AssignedRow: Identifiable {
    public let row: Page
    public let database: Page
    public let date: Date
    public var id: UUID { row.uuid }
}
