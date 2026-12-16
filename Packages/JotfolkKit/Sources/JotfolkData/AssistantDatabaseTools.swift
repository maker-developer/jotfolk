import Foundation
import SwiftData
import JotfolkCore

// Jot and databases: it reads their properties and rows, adds and changes rows, adds
// properties and makes new databases (a project's tasks, a reading list). Each database it
// changes in an answer gets one card, whose Undo puts all of it back.

extension AssistantTools {
    static let databaseTools: Set<String> = ["create_database", "add_rows", "update_rows", "add_property"]

    // MARK: Reading

    /// A database's properties (with their options) and rows (with short ids), for the model.
    func databaseOutline(_ page: Page, limit: Int = 80) -> String {
        guard let database = page.database else { return "[database]" }
        let properties = database.orderedProperties
        let schema = properties.map { property -> String in
            var line = "\(property.name) (\(property.type.rawValue)"
            let options = property.settings.options.map { option in
                property.type == .person && option.id == People.currentID ? option.name + " [the person you talk to]" : option.name
            }
            if !options.isEmpty { line += ": " + options.joined(separator: " | ") }
            return line + ")"
        }
        var lines = ["Properties: " + (["Name (title)"] + schema).joined(separator: ", ")]
        let rows = database.liveRows
        let refs = BlockRefs.refs(for: rows.map(\.uuid))
        for row in rows.prefix(limit) {
            var parts = [row.title.isEmpty ? "Untitled" : row.title]
            for property in properties {
                let text = cellText(property, in: row)
                if !text.isEmpty { parts.append("\(property.name): \(text)") }
            }
            lines.append("- [\(refs[row.uuid] ?? "")] " + parts.joined(separator: " · "))
        }
        if rows.isEmpty { lines.append("(no rows yet)") }
        if rows.count > limit { lines.append("… and \(rows.count - limit) more rows.") }
        return lines.joined(separator: "\n")
    }

    /// A value as the model writes it: days as yyyy-MM-dd.
    private func cellText(_ property: PropertyDefinition, in row: Page) -> String {
        let value = repository.value(of: property.uuid, in: row)
        if property.type == .date, let date = value.date {
            let start = DueDay(date, calendar: calendar).string
            guard let end = value.dateEnd else { return start }
            return start + "/" + DueDay(end, calendar: calendar).string
        }
        return value.display(for: property.type, options: property.settings.options)
    }

    /// The database a reference names: by id or title, else the open one, else the only one
    /// shown in the open page.
    public func findDatabase(_ reference: String?) -> Page? {
        let reference = (reference ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !reference.isEmpty {
            if let id = UUID(uuidString: reference), let page = repository.page(with: id), !page.isTrashed, page.kind == .database {
                return page
            }
            let folded = Self.fold(reference)
            return repository.databasePages()
                .filter { !$0.isTrashed && Self.fold($0.title) == folded }
                .max { $0.updatedAt < $1.updatedAt }
        }
        guard let id = openPageID, let open = repository.page(with: id), !open.isTrashed else { return nil }
        if open.kind == .database { return open }
        let embedded = embeddedDatabases(in: open)
        return embedded.count == 1 ? embedded[0] : nil
    }

    func embeddedDatabases(in page: Page) -> [Page] {
        page.orderedBlocks
            .filter { $0.type == .databaseEmbed }
            .compactMap { $0.linkedPageID.flatMap { repository.page(with: $0) } }
            .filter { !$0.isTrashed && $0.kind == .database }
    }

    /// Whether a database is the open page or shown in it: changing it doesn't ask.
    func isInFront(_ database: Page) -> Bool {
        guard let id = openPageID else { return false }
        if database.uuid == id { return true }
        guard let open = repository.page(with: id) else { return false }
        return embeddedDatabases(in: open).contains { $0.uuid == database.uuid }
    }

    // MARK: Creating

    func createDatabase(_ args: JSONValue) -> Outcome {
        let title = (args["title"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return Outcome(response: ["error": "A title is needed."]) }
        var host: Page?
        if let reference = args["in_page"]?.stringValue, !reference.isEmpty {
            guard let page = findPage(reference) ?? (reference.lowercased() == "open" ? openPage : nil), page.kind != .database else {
                return Outcome(response: ["error": "No page matches in_page. Create the page first with create_page, then pass its id."])
            }
            host = page
        }
        var parent: Page?
        if host == nil, let reference = args["parent"]?.stringValue, !reference.isEmpty {
            guard let page = findPage(reference), page.kind != .database else {
                return Outcome(response: ["error": "No parent page matches that id or title."])
            }
            parent = page
        }
        let page: Page
        var blockIDs: [UUID] = []
        if let host {
            let made = repository.insertDatabase(in: host, after: host.orderedBlocks.last, names: databaseNames)
            page = made.database
            blockIDs = [made.block.uuid]
        } else {
            page = repository.createDatabase(parent: parent, names: databaseNames)
        }
        repository.rename(page, to: title)
        guard let database = page.database else { return Outcome(response: ["error": "The database couldn't be made."]) }

        // Its own Status and Date take the first status and date asked for; the rest are added.
        var warnings: [String] = []
        var claimed = Set<UUID>()
        for spec in (args["properties"]?.arrayValue ?? []).prefix(20) {
            let name = (spec["name"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, let type = JotCell.propertyType(spec["type"]?.stringValue ?? "text") else {
                warnings.append("Skipped a property without a name or with a type that can't be made.")
                continue
            }
            let options = (spec["options"]?.arrayValue ?? []).compactMap(\.stringValue)
            if type == .status || type == .date,
               let existing = database.orderedProperties.first(where: { $0.type == type && !claimed.contains($0.uuid) }) {
                claimed.insert(existing.uuid)
                if existing.name != name { repository.renameProperty(existing, to: name) }
                if type == .status { setStatusOptions(options, of: existing) }
                continue
            }
            guard !database.orderedProperties.contains(where: { Self.fold($0.name) == Self.fold(name) }) else { continue }
            let property = repository.addProperty(name, type: type, to: database, names: databaseNames)
            claimed.insert(property.uuid)
            // People come from who is in the page, never from names alone.
            if type != .person {
                for option in options.prefix(30) { repository.addOption(option, to: property) }
            }
        }
        var edit = DatabaseEdit()
        warnings += addRows(args["rows"]?.arrayValue ?? [], to: database, edit: &edit)
        let change = AssistantChange(
            kind: .createdPage,
            pageID: page.uuid,
            pageTitle: title,
            detail: String(edit.addedRows.count),
            createdPageIDs: [page.uuid],
            createdBlockIDs: blockIDs,
            database: edit
        )
        var response: [String: JSONValue] = [
            "created_database_id": .string(page.uuid.uuidString),
            "rows_now": .number(Double(database.liveRows.count)),
            "content": .string(databaseOutline(page)),
        ]
        if database.liveRows.isEmpty {
            response["note"] = "It has no rows yet. If the person asked for rows, add them now with add_rows; don't say it has any until a result shows them."
        }
        if !warnings.isEmpty { response["warnings"] = .array(warnings.prefix(10).map(JSONValue.string)) }
        return Outcome(response: .object(response), change: change)
    }

    /// A new status keeps its three groups: the names asked for take the places of the
    /// defaults in order (to do, in progress, done); more become extra options to do.
    private func setStatusOptions(_ names: [String], of property: PropertyDefinition) {
        let names = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !names.isEmpty else { return }
        var config = property.settings
        for (index, name) in names.prefix(config.options.count).enumerated() {
            config.options[index].name = name
        }
        property.settings = config
        for name in names.dropFirst(config.options.count) {
            repository.addOption(name, to: property)
        }
    }

    // MARK: Rows

    func addRowsTool(_ args: JSONValue) -> Outcome {
        guard let page = findDatabase(args["database"]?.stringValue), let database = page.database else {
            return Outcome(response: ["error": "No database matches. Pass its id or title (read_page shows databases)."])
        }
        let specs = args["rows"]?.arrayValue ?? []
        guard !specs.isEmpty else { return Outcome(response: ["error": "No rows to add."]) }
        return changingDatabase(page) { edit in
            let warnings = addRows(specs, to: database, edit: &edit)
            return [
                "added": .number(Double(min(specs.count, 100))),
                "rows_now": .number(Double(database.liveRows.count)),
                "warnings": .array(warnings.prefix(10).map(JSONValue.string)),
            ]
        }
    }

    func updateRows(_ args: JSONValue) -> Outcome {
        guard let page = findDatabase(args["database"]?.stringValue), let database = page.database else {
            return Outcome(response: ["error": "No database matches. Pass its id or title (read_page shows databases)."])
        }
        let specs = args["rows"]?.arrayValue ?? []
        guard !specs.isEmpty else { return Outcome(response: ["error": "No rows to change."]) }
        // Every row must be found first, so nothing changes halfway.
        var targets: [(Page, JSONValue)] = []
        var missing: [String] = []
        for spec in specs.prefix(100) {
            let reference = spec["row"]?.stringValue ?? ""
            if let row = findRow(reference, in: database) {
                targets.append((row, spec))
            } else {
                missing.append(reference)
            }
        }
        guard missing.isEmpty else {
            return Outcome(response: ["error": .string("Rows not found: \(missing.prefix(10).joined(separator: ", ")). Nothing was changed; use the ids in brackets from read_page.")])
        }
        return changingDatabase(page) { edit in
            var warnings: [String] = []
            for (row, spec) in targets {
                remember(row, in: database, edit: &edit)
                if let title = spec["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                    row.title = title
                    row.updatedAt = .now
                }
                warnings += setValues(spec["values"], of: row, in: database, edit: &edit)
            }
            return [
                "changed": .number(Double(targets.count)),
                "rows_now": .number(Double(database.liveRows.count)),
                "warnings": .array(warnings.prefix(10).map(JSONValue.string)),
            ]
        }
    }

    func addPropertyTool(_ args: JSONValue) -> Outcome {
        guard let page = findDatabase(args["database"]?.stringValue), let database = page.database else {
            return Outcome(response: ["error": "No database matches. Pass its id or title (read_page shows databases)."])
        }
        let name = (args["name"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let type = JotCell.propertyType(args["type"]?.stringValue ?? "text") else {
            return Outcome(response: ["error": "A property needs a name and one of these types: text, number, date, status, select, multi_select, checkbox, url, person."])
        }
        if let existing = database.orderedProperties.first(where: { Self.fold($0.name) == Self.fold(name) }) {
            return Outcome(response: ["error": .string("“\(existing.name)” is already a property (\(existing.type.rawValue)).")])
        }
        return changingDatabase(page) { edit in
            let property = repository.addProperty(name, type: type, to: database, names: databaseNames)
            for option in (args["options"]?.arrayValue ?? []).compactMap(\.stringValue).prefix(30) where type != .person {
                repository.addOption(option, to: property)
            }
            edit.addedProperties.append(property.uuid)
            return ["added_property": .string(name)]
        }
    }

    /// Runs changes to a database as part of its one card for this answer, and answers with
    /// what it looks like after.
    private func changingDatabase(_ page: Page, _ body: (inout DatabaseEdit) -> [String: JSONValue]) -> Outcome {
        var edit = edits.databases[page.uuid] ?? DatabaseEdit()
        var response = body(&edit)
        edits.databases[page.uuid] = edit
        if response["warnings"]?.arrayValue?.isEmpty == true { response["warnings"] = nil }
        response["content"] = .string(String(databaseOutline(page).prefix(6000)))
        let id = edits.changeIDs[page.uuid] ?? UUID()
        edits.changeIDs[page.uuid] = id
        let change = AssistantChange(id: id, kind: .editedDatabase, pageID: page.uuid, pageTitle: page.title, database: edit)
        return Outcome(response: .object(response), change: change)
    }

    /// Adds rows with their values; returns what couldn't be set.
    private func addRows(_ specs: [JSONValue], to database: Database, edit: inout DatabaseEdit) -> [String] {
        var warnings: [String] = []
        for spec in specs.prefix(100) {
            let title = (spec["title"]?.stringValue ?? spec["name"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let row = repository.addRow(to: database, title: title)
            edit.addedRows.append(row.uuid)
            warnings += setValues(spec["values"], of: row, in: database, edit: &edit)
        }
        return warnings
    }

    /// Sets the values given by property name. New select and multi-select options are added;
    /// a status takes only one of its own options.
    private func setValues(_ values: JSONValue?, of row: Page, in database: Database, edit: inout DatabaseEdit) -> [String] {
        var warnings: [String] = []
        for (name, written) in values?.objectValue ?? [:] {
            guard let property = database.orderedProperties.first(where: { Self.fold($0.name) == Self.fold(name) }) else {
                warnings.append("No property “\(name)”: add it with add_property first.")
                continue
            }
            guard let input = JotCell.input(written, for: property.type) else {
                warnings.append("“\(name)” (\(property.type.rawValue)) can't be set to \(written.stringValue ?? "that").")
                continue
            }
            var value = CellValue()
            switch input {
            case .clear: break
            case .text(let text): value.text = text
            case .url(let url): value.url = url
            case .number(let number): value.number = number
            case .bool(let bool): value.bool = bool
            case .date(let start, let end):
                // A past day can be right (a log, what was done), so it is set, with a word.
                if start < today {
                    warnings.append("“\(property.name)” of “\(row.title)” is \(dayLine(start)), before today, \(dayLine(today)): check that's what the person meant.")
                }
                value.date = start.date(calendar: calendar)
                value.dateEnd = end?.date(calendar: calendar)
            case .options(let names):
                for optionName in names {
                    if let option = JotCell.option(named: optionName, in: property.settings.options, isStatus: property.type == .status) {
                        value.optionIDs.append(option.id)
                    } else if property.type == .status {
                        let choices = property.settings.options.map(\.name).joined(separator: ", ")
                        warnings.append("“\(optionName)” isn't a status of “\(property.name)”: use one of \(choices).")
                    } else if property.type == .person {
                        let choices = property.settings.options.map(\.name).joined(separator: ", ")
                        warnings.append(choices.isEmpty
                            ? "“\(property.name)” has nobody to choose yet: the person picks people in the app first."
                            : "“\(optionName)” isn't one of the people of “\(property.name)”: use one of \(choices).")
                    } else {
                        value.optionIDs.append(repository.addOption(optionName, to: property).id)
                    }
                }
                if value.optionIDs.isEmpty, property.type == .status || property.type == .person { continue }
            }
            repository.setValue(value, for: property, in: row)
        }
        return warnings
    }

    /// Keeps a row as it was before its first change in this answer.
    private func remember(_ row: Page, in database: Database, edit: inout DatabaseEdit) {
        guard !edit.previous.contains(where: { $0.rowID == row.uuid }), !edit.addedRows.contains(row.uuid) else { return }
        var cells: [UUID: RowSnapshot.Cell] = [:]
        for property in database.orderedProperties where !property.type.isComputed {
            cells[property.uuid] = RowSnapshot.Cell(repository.value(of: property.uuid, in: row))
        }
        edit.previous.append(RowSnapshot(rowID: row.uuid, title: row.title, cells: cells))
    }

    /// A row by its short id, else by its title.
    private func findRow(_ reference: String, in database: Database) -> Page? {
        let rows = database.liveRows
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let folded = Self.fold(trimmed)
        let byTitle = rows.filter { Self.fold($0.title) == folded }
        if byTitle.count == 1 { return byTitle[0] }
        return BlockRefs.match(trimmed, in: rows.map(\.uuid)).flatMap { id in rows.first { $0.uuid == id } }
    }

    // MARK: Undo

    /// Puts a database back as it was before the answer: its new rows and properties go, the
    /// rows it changed get their titles and values back.
    func undoDatabase(_ change: AssistantChange) {
        defer { edits.forget(change.pageID) }
        guard let edit = change.database, let page = repository.page(with: change.pageID), let database = page.database else { return }
        for id in edit.addedRows {
            if let row = repository.page(with: id) { repository.deletePermanently(row) }
        }
        for id in edit.addedProperties {
            if let property = database.property(id) { repository.deleteProperty(property) }
        }
        for snapshot in edit.previous {
            guard let row = repository.page(with: snapshot.rowID) else { continue }
            row.title = snapshot.title
            for (id, cell) in snapshot.cells {
                if let property = database.property(id) { repository.setValue(cell.value, for: property, in: row) }
            }
            row.updatedAt = .now
        }
    }

    // MARK: Declarations

    nonisolated static let databaseDeclarations: [JSONValue] = [
        [
            "name": "create_database",
            "description": "Makes a database: a table of rows with properties (a project's tasks with status and dates, a reading list, exams). With in_page it is shown inside that page (make the page first with create_page). Give its properties and, if you know them, its rows. Every database starts with a status and a date property: name them with the first status and date you list.",
            "parameters": [
                "type": "object",
                "properties": [
                    "title": ["type": "string"],
                    "in_page": ["type": "string", "description": "Page id to show it in, at the end. Omit for a page of its own."],
                    "parent": ["type": "string", "description": "Without in_page: the page to put it under."],
                    "properties": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "name": ["type": "string"],
                                "type": ["type": "string", "enum": ["text", "number", "date", "status", "select", "multi_select", "checkbox", "url", "person"]],
                                "options": ["type": "array", "items": ["type": "string"], "description": "For select, multi_select and status (status: to do, in progress, done, in that order)."],
                            ],
                            "required": ["name", "type"],
                        ],
                    ],
                    "rows": rowsSchema,
                ],
                "required": ["title"],
            ],
        ],
        [
            "name": "add_rows",
            "description": "Adds rows to a database, with their values by property name. Read it first (read_page) to see its properties and options.",
            "parameters": [
                "type": "object",
                "properties": [
                    "database": ["type": "string", "description": "Database id or title. Omit for the open one."],
                    "rows": rowsSchema,
                ],
                "required": ["rows"],
            ],
        ],
        [
            "name": "update_rows",
            "description": "Changes rows of a database: their title or values by property name. Only the values given change; null clears one.",
            "parameters": [
                "type": "object",
                "properties": [
                    "database": ["type": "string", "description": "Database id or title. Omit for the open one."],
                    "rows": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "row": ["type": "string", "description": "The row's id in brackets, or its title."],
                                "title": ["type": "string"],
                                "values": valuesSchema,
                            ],
                            "required": ["row"],
                        ],
                    ],
                ],
                "required": ["rows"],
            ],
        ],
        [
            "name": "add_property",
            "description": "Adds a property (a column) to a database.",
            "parameters": [
                "type": "object",
                "properties": [
                    "database": ["type": "string", "description": "Database id or title. Omit for the open one."],
                    "name": ["type": "string"],
                    "type": ["type": "string", "enum": ["text", "number", "date", "status", "select", "multi_select", "checkbox", "url", "person"]],
                    "options": ["type": "array", "items": ["type": "string"]],
                ],
                "required": ["name", "type"],
            ],
        ],
    ]

    nonisolated private static let valuesSchema: JSONValue = [
        "type": "object",
        "description": "Property name → value: text; a number; a day yyyy-MM-dd or a range yyyy-MM-dd/yyyy-MM-dd; true or false; an option's name (select, status) or a list of names (multi_select); for person, names of the people listed in that property (you can't add others: people are added from who the page is shared with).",
    ]

    nonisolated private static let rowsSchema: JSONValue = [
        "type": "array",
        "description": "At most 100 rows.",
        "items": [
            "type": "object",
            "properties": [
                "title": ["type": "string"],
                "values": valuesSchema,
            ],
            "required": ["title"],
        ],
    ]
}
