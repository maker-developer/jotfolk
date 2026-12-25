import Foundation
import SwiftData
import JotfolkCore

// Jot and databases: it reads their properties and rows, adds and changes rows, adds
// properties and makes new databases (a project's tasks, a reading list). Each database it
// changes in an answer gets one card, whose Undo puts all of it back.

extension AssistantTools {
    static let databaseTools: Set<String> = ["create_database", "add_rows", "update_rows", "add_property", "set_view", "delete_rows", "rename_property"]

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
        var lines = ["Properties: " + (["\(databaseNames.title) (title)"] + schema).joined(separator: ", ")]
        lines.append("Views: " + database.orderedViews.map { viewLine($0, in: database) }.joined(separator: " · "))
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
        let sums = properties.compactMap { sumLine($0, of: rows) }
        if !sums.isEmpty { lines.append("Exact, over all \(rows.count) rows: " + sums.joined(separator: " · ")) }
        return lines.joined(separator: "\n")
    }

    /// A column's sum and average, so nobody adds up by heart or copies an old total.
    private func sumLine(_ property: PropertyDefinition, of rows: [Page]) -> String? {
        guard [.number, .formula, .rollup].contains(property.type) else { return nil }
        let numbers = rows.compactMap { row -> Double? in
            let value = repository.value(of: property, in: row)
            guard property.type != .number else { return value.number }
            if case .number(let number)? = value.result { return number }
            return nil
        }.filter(\.isFinite)
        guard numbers.count > 1 else { return nil }
        func plain(_ number: Double) -> String { number.formatted(.number.grouping(.never).precision(.fractionLength(0...4)).locale(Locale(identifier: "en_US_POSIX"))) }
        let sum = numbers.reduce(0, +)
        let some = numbers.count < rows.count ? ", \(numbers.count) with a value" : ""
        return "\(property.name) sum \(plain(sum)), average \(plain(sum / Double(numbers.count)))\(some)"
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
            guard let page = databaseHost(reference), page.kind != .database else {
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

        // It has what was asked for, in that order. The Status and Date a new one comes with are
        // only for when nothing was.
        var warnings: [String] = []
        var asked: [(name: String, type: PropertyType, options: [String])] = []
        for spec in (args["properties"]?.arrayValue ?? []).prefix(20) {
            let name = (spec["name"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, let type = JotCell.propertyType(spec["type"]?.stringValue ?? "text") else {
                warnings.append("Skipped a property without a name or with a type that can't be made.")
                continue
            }
            // The column of the names is already there: it's the rows' titles.
            guard !(type == .text && isTitleColumn(name)), !asked.contains(where: { Self.fold($0.name) == Self.fold(name) }) else { continue }
            asked.append((name, type, (spec["options"]?.arrayValue ?? []).compactMap(\.stringValue)))
        }
        if args["properties"]?.arrayValue?.isEmpty == false { repository.clearProperties(of: database) }
        for (name, type, options) in asked {
            let property = repository.addProperty(name, type: type, to: database, names: databaseNames)
            if type == .status {
                setStatusOptions(options, of: property)
            } else if type != .person {
                // People come from who is in the page, never from names alone.
                for option in options.prefix(30) { repository.addOption(option, to: property) }
            }
        }
        repository.settleBoards(of: database)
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

    /// Whether a name is that of the column with the rows' titles.
    private func isTitleColumn(_ name: String) -> Bool {
        ["name", "title", "nombre", "titulo", Self.fold(databaseNames.title)].contains(Self.fold(name))
    }

    /// The page a new database is to be shown in, by id, title or as "open".
    func databaseHost(_ reference: String) -> Page? {
        findPage(reference) ?? (reference.lowercased() == "open" ? openPage : nil)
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
        let known = Set(database.liveRows.map(\.uuid))
        var outcome = changingDatabase(page) { edit in
            let warnings = addRows(specs, to: database, edit: &edit)
            return [
                "added": .number(Double(min(specs.count, 100))),
                "rows_now": .number(Double(database.liveRows.count)),
                "warnings": .array(warnings.prefix(10).map(JSONValue.string)),
            ]
        }
        outcome.touched = database.liveRows.map(\.uuid).filter { !known.contains($0) }
        return outcome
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
        var outcome = changingDatabase(page) { edit in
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
        outcome.touched = targets.map(\.0.uuid)
        return outcome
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

    /// Moves rows to the Trash, where they can be restored.
    func deleteRows(_ args: JSONValue) -> Outcome {
        guard let page = findDatabase(args["database"]?.stringValue), let database = page.database else {
            return Outcome(response: ["error": "No database matches. Pass its id or title (read_page shows databases)."])
        }
        let references = pageList(args["rows"])
        let rows = references.map { ($0, findRow($0, in: database)) }
        let missing = rows.filter { $0.1 == nil }.map(\.0)
        guard !rows.isEmpty, missing.isEmpty else {
            return Outcome(response: ["error": .string("Rows not found: \(missing.prefix(10).joined(separator: ", ")). Nothing was removed; use the ids in brackets from read_page.")])
        }
        return changingDatabase(page) { edit in
            for row in rows.compactMap(\.1) where row.trashedAt == nil {
                repository.deleteRow(row)
                edit.trashedRows = (edit.trashedRows ?? []) + [row.uuid]
            }
            return ["trashed": .number(Double(rows.count)), "rows_now": .number(Double(database.liveRows.count))]
        }
    }

    func renamePropertyTool(_ args: JSONValue) -> Outcome {
        guard let page = findDatabase(args["database"]?.stringValue), let database = page.database else {
            return Outcome(response: ["error": "No database matches. Pass its id or title (read_page shows databases)."])
        }
        let old = args["name"]?.stringValue ?? "", new = (args["new_name"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let property = database.orderedProperties.first(where: { Self.fold($0.name) == Self.fold(old) }) else {
            return Outcome(response: ["error": .string("No property is called “\(old)”.")])
        }
        guard !new.isEmpty, !database.orderedProperties.contains(where: { $0.uuid != property.uuid && Self.fold($0.name) == Self.fold(new) }) else {
            return Outcome(response: ["error": "Give a new name that no other property has."])
        }
        return changingDatabase(page) { edit in
            var renamed = edit.renamed ?? [:]
            if renamed[property.uuid] == nil { renamed[property.uuid] = property.name }
            edit.renamed = renamed
            repository.renameProperty(property, to: new)
            return ["renamed": .string(new)]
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
            if let data = picture(spec["image"]) { repository.setCover(row, imageData: data) }
        }
        return warnings
    }

    /// Sets the values given by property name. New select and multi-select options are added;
    /// a status takes only one of its own options.
    private func setValues(_ values: JSONValue?, of row: Page, in database: Database, edit: inout DatabaseEdit) -> [String] {
        var warnings: [String] = []
        for (name, written) in values?.objectValue ?? [:] {
            guard let property = database.orderedProperties.first(where: { Self.fold($0.name) == Self.fold(name) }) else {
                if isTitleColumn(name) {
                    if row.title.isEmpty, let title = written.stringValue { row.title = title }
                    continue
                }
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
    func findRow(_ reference: String, in database: Database) -> Page? {
        let rows = database.liveRows
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let folded = Self.fold(trimmed)
        let byTitle = rows.filter { Self.fold($0.title) == folded }
        if byTitle.count == 1 { return byTitle[0] }
        return BlockRefs.match(trimmed, in: rows.map(\.uuid)).flatMap { id in rows.first { $0.uuid == id } }
    }

    // MARK: Views

    /// A view in a few words: "By date (calendar, 1 filter, sorted by Date)".
    func viewLine(_ view: ViewDefinition, in database: Database) -> String {
        func name(_ id: UUID) -> String? { id == DatabaseField.title ? databaseNames.title : database.property(id)?.name }
        let config = view.settings
        var parts = [view.type.rawValue]
        if config.filterCount > 0 { parts.append("\(config.filterCount) filter\(config.filterCount == 1 ? "" : "s")") }
        let sorts = config.sorts.compactMap { sort in name(sort.property).map { sort.ascending ? $0 : $0 + " descending" } }
        if !sorts.isEmpty { parts.append("sorted by " + sorts.joined(separator: ", ")) }
        if [.board, .table, .list, .chart].contains(view.type), let group = config.groupBy.flatMap(name) { parts.append("grouped by " + group) }
        return "\(view.name) (\(parts.joined(separator: ", ")))"
    }

    /// Changes how a view shows its rows, or adds a view. Everything is read before anything
    /// changes, so a wrong name leaves the view as it was.
    func setView(_ args: JSONValue) -> Outcome {
        guard let page = findDatabase(args["database"]?.stringValue), let database = page.database else {
            return Outcome(response: ["error": "No database matches. Pass its id or title (read_page shows databases)."])
        }
        return trying {
            let type = try viewType(args["type"]?.stringValue)
            let name = (args["new"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let existing = name.isEmpty ? try findView(args["view"]?.stringValue, in: database) : nil
            if !name.isEmpty, database.orderedViews.contains(where: { Self.fold($0.name) == Self.fold(name) }) {
                throw ToolFailure("There is already a view called “\(name)”: change it by passing it as view.")
            }
            let filters = try args["filters"]?.arrayValue.map { try $0.map { try viewFilter($0, in: database) } }
            let sorts = try args["sorts"]?.arrayValue.map { try $0.map { try viewSort($0, in: database) } }
            let group = args["group"]?.stringValue
            let finalType = type ?? existing?.type ?? .table
            let grouping = try group.flatMap { $0.isEmpty ? nil : try groupProperty($0, for: finalType, in: database) }
            guard existing == nil || type != nil || filters != nil || sorts != nil || group != nil else {
                throw ToolFailure("Nothing to change: give type, filters, sorts or group.")
            }

            var memory = ChangeMemory(action: existing == nil ? .newView : .view)
            let view = existing ?? repository.addView(name, type: finalType, to: database)
            memory.view = existing.map { .init(id: $0.uuid, type: $0.typeRaw, config: $0.config) } ?? .init(id: view.uuid)
            if view.type != finalType { view.type = finalType }
            var config = view.settings
            if let filters {
                config.filters = filters
                config.filterGroups = nil
            }
            if let sorts { config.sorts = sorts }
            if group != nil { config.groupBy = grouping?.uuid }
            // A board or a chart is nothing without its groups.
            if finalType == .board || finalType == .chart,
               config.groupBy.flatMap(database.property).map({ Self.canGroup($0.type, in: finalType) }) != true {
                config.groupBy = database.orderedProperties.first { $0.type == .status || $0.type == .select }?.uuid
            }
            repository.setSettings(config, of: view)
            let change = AssistantChange(kind: .arrangedPages, pageID: page.uuid, pageTitle: page.title, detail: view.name, memory: memory)
            return Outcome(response: [
                "view": .string(viewLine(view, in: database)),
                "views": .array(database.orderedViews.map { .string($0.name) }),
                "rows_shown": .number(Double(repository.rows(of: database, in: view).count)),
            ], change: change)
        }
    }

    /// The kinds of view Jot can make; a form is the person's to set up.
    nonisolated static let viewTypes: [DatabaseViewType] = [.table, .board, .calendar, .gallery, .list, .timeline, .chart]

    private func viewType(_ name: String?) throws -> DatabaseViewType? {
        guard let name, !name.isEmpty else { return nil }
        guard let type = DatabaseViewType(rawValue: name.lowercased()), Self.viewTypes.contains(type) else {
            throw ToolFailure("Type must be one of: \(Self.viewTypes.map(\.rawValue).joined(separator: ", ")).")
        }
        return type
    }

    private func findView(_ reference: String?, in database: Database) throws -> ViewDefinition {
        let views = database.orderedViews
        let reference = (reference ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let found = reference.isEmpty ? views.first : views.first { Self.fold($0.name) == Self.fold(reference) }
        guard let found else {
            throw ToolFailure("No view “\(reference)”. Its views: \(views.map(\.name).joined(separator: ", ")). To add one, pass new.")
        }
        return found
    }

    /// A property by name; `nil` is the rows' title.
    private func viewProperty(_ name: String?, in database: Database) throws -> PropertyDefinition? {
        let folded = Self.fold((name ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        let properties = database.orderedProperties
        if let property = properties.first(where: { Self.fold($0.name) == folded }) { return property }
        if isTitleColumn(folded) { return nil }
        throw ToolFailure("No property “\(name ?? "")”. Its properties: \(([databaseNames.title] + properties.map(\.name)).joined(separator: ", ")).")
    }

    private func viewSort(_ value: JSONValue, in database: Database) throws -> ViewSort {
        let property = try viewProperty(value["property"]?.stringValue ?? value.stringValue, in: database)
        return ViewSort(property: property?.uuid ?? DatabaseField.title, ascending: value["descending"]?.boolValue != true)
    }

    private func viewFilter(_ value: JSONValue, in database: Database) throws -> ViewFilter {
        let property = try viewProperty(value["property"]?.stringValue, in: database)
        let name = property?.name ?? databaseNames.title
        let valid = FilterOperator.available(for: property?.type)
        guard let op = valid.first(where: { Self.fold($0.rawValue) == Self.fold(value["op"]?.stringValue ?? "") }) else {
            throw ToolFailure("“\(name)” takes one of these: \(valid.map(\.rawValue).joined(separator: ", ")).")
        }
        var filter = ViewFilter(property: property?.uuid ?? DatabaseField.title, op: op)
        guard op.needsValue else { return filter }
        guard let given = value["value"], let text = given.stringValue, !text.isEmpty else {
            throw ToolFailure("The filter on “\(name)” needs a value.")
        }
        filter.text = text
        switch property?.type {
        case .number, .uniqueID, .formula, .rollup:
            if case .number(let number) = JotCell.input(given, for: .number) { filter.number = number }
            let takesWords = property?.type == .formula || property?.type == .rollup
            if filter.number == nil, !takesWords || op == .greaterThan || op == .lessThan {
                throw ToolFailure("The filter on “\(name)” needs a number.")
            }
        case .date, .createdTime, .editedTime:
            guard let day = DueDay(string: text) else { throw ToolFailure("The filter on “\(name)” needs a day, yyyy-MM-dd.") }
            filter.date = day.date(calendar: calendar)
        case .select, .status, .multiSelect, .person:
            let options = property?.settings.options ?? []
            guard let option = JotCell.option(named: text, in: options, isStatus: property?.type == .status) else {
                throw ToolFailure("“\(name)” has no option “\(text)”. It has: \(options.map(\.name).joined(separator: ", ")).")
            }
            filter.optionID = option.id
        default:
            break
        }
        return filter
    }

    /// Boards and charts are made of options; tables and lists can also go by day or check.
    private static func canGroup(_ type: PropertyType, in view: DatabaseViewType) -> Bool {
        switch view {
        case .board: [.status, .select, .person].contains(type)
        case .table, .list, .chart: DatabaseGrouping.canGroup(by: type)
        default: false
        }
    }

    private func groupProperty(_ name: String, for type: DatabaseViewType, in database: Database) throws -> PropertyDefinition {
        guard let property = try viewProperty(name, in: database), Self.canGroup(property.type, in: type) else {
            let fitting = database.orderedProperties.filter { Self.canGroup($0.type, in: type) }.map(\.name)
            throw ToolFailure(fitting.isEmpty
                ? "A \(type.rawValue) here has nothing to group by."
                : "A \(type.rawValue) can't be grouped by “\(name)”. It can by: \(fitting.joined(separator: ", ")).")
        }
        return property
    }

    /// Puts a view back as it was, or takes away the one it added.
    func undoView(_ before: ChangeMemory.ViewBefore) {
        guard let view = repository.view(with: before.id) else { return }
        guard let type = before.type, let config = before.config else { return repository.deleteView(view) }
        view.typeRaw = type
        repository.setSettings(ViewConfig.decode(config), of: view)
        view.config = config
    }

    // MARK: Undo

    /// Puts a database back as it was before the answer: its new rows and properties go, the
    /// rows it changed get their titles and values back.
    func undoDatabase(_ change: AssistantChange) {
        defer { edits.forget(change.pageID) }
        guard let edit = change.database, let page = repository.page(with: change.pageID), let database = page.database else { return }
        for id in edit.trashedRows ?? [] {
            if let row = repository.page(with: id) { row.trashedAt = nil; row.updatedAt = .now }
        }
        for (id, name) in edit.renamed ?? [:] {
            if let property = database.property(id) { repository.renameProperty(property, to: name) }
        }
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
            "description": "Makes a database: rows with properties (a project's tasks with status and dates, a reading list, exams), on a page of its own or inside one. It gets exactly the properties you list, in that order. The rows' titles are its first column, called “Name” (“Nombre” in Spanish): never list that one.",
            "parameters": [
                "type": "object",
                "properties": [
                    "title": ["type": "string"],
                    "in_page": ["type": "string", "description": "Page id to show it in, at the end."],
                    "parent": ["type": "string", "description": "Or the page to put it under."],
                    "properties": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "name": ["type": "string"],
                                "type": ["type": "string", "enum": ["text", "number", "date", "status", "select", "multi_select", "checkbox", "url", "person"]],
                                "options": ["type": "array", "items": ["type": "string"], "description": "For select, multi_select and status (to do, in progress, done, in that order)."],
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
            "description": "Adds rows to a database. Read it first (read_page) to see its properties and options.",
            "parameters": [
                "type": "object",
                "properties": [
                    "database": ["type": "string", "description": "Database id or title. Omit for the open one."],
                    "rows": sameRows,
                ],
                "required": ["rows"],
            ],
        ],
        [
            "name": "update_rows",
            "description": "Changes rows of a database. Only the values given change; null clears one.",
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
                                "values": ["type": "object", "description": "As in create_database."],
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
        [
            "name": "delete_rows",
            "description": "Moves rows of a database to the Trash (they can be restored). The app asks the person to confirm.",
            "parameters": [
                "type": "object",
                "properties": [
                    "database": ["type": "string", "description": "Database id or title. Omit for the open one."],
                    "rows": ["type": "array", "items": ["type": "string"], "description": "The rows' ids, in brackets in read_page."],
                ],
                "required": ["rows"],
            ],
        ],
        [
            "name": "rename_property",
            "description": "Gives a database's property (a column) another name.",
            "parameters": [
                "type": "object",
                "properties": [
                    "database": ["type": "string", "description": "Database id or title. Omit for the open one."],
                    "name": ["type": "string", "description": "The name it has."],
                    "new_name": ["type": "string"],
                ],
                "required": ["name", "new_name"],
            ],
        ],
        [
            "name": "set_view",
            "description": "Changes one of a database's views, or adds one with new. filters and sorts replace those it has; an empty list clears them. read_page shows its views.",
            "parameters": [
                "type": "object",
                "properties": [
                    "database": ["type": "string", "description": "Database id or title. Omit for the open one."],
                    "view": ["type": "string", "description": "The view's name; omit for the first."],
                    "new": ["type": "string", "description": "Instead of view: the name of a view to add."],
                    "type": ["type": "string", "enum": .array(viewTypes.map { .string($0.rawValue) })],
                    "filters": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": [
                                "property": ["type": "string", "description": "Property name, or Name for the title."],
                                "op": ["type": "string", "enum": .array(FilterOperator.allCases.map { .string($0.rawValue) })],
                                "value": ["type": "string", "description": "A word, number, option's name or day yyyy-MM-dd."],
                            ],
                            "required": ["property", "op"],
                        ],
                    ],
                    "sorts": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "properties": ["property": ["type": "string"], "descending": ["type": "boolean"]],
                            "required": ["property"],
                        ],
                    ],
                    "group": ["type": "string", "description": "Property to group by; empty to stop."],
                ],
            ],
        ],
    ]

    nonisolated private static let valuesSchema: JSONValue = [
        "type": "object",
        "description": "Property name → value: text; a number; true or false; a day yyyy-MM-dd or a range yyyy-MM-dd/yyyy-MM-dd; an option's name, or a list of them for multi_select; for person, only names listed in that property.",
    ]

    nonisolated private static let rowsSchema: JSONValue = [
        "type": "array",
        "description": "At most 100 rows.",
        "items": [
            "type": "object",
            "properties": [
                "title": ["type": "string"],
                "values": valuesSchema,
                "image": ["type": "string", "description": "Its cover, seen in a gallery: an image_id."],
                "draw": ["type": "string", "description": "Or what to draw for it."],
            ],
            "required": ["title"],
        ],
    ]

    /// The same, for the tool that adds them to one there is.
    nonisolated private static let sameRows: JSONValue = [
        "type": "array",
        "description": "As in create_database, 100 at most.",
        "items": [
            "type": "object",
            "properties": ["title": ["type": "string"], "values": ["type": "object"], "image": ["type": "string"], "draw": ["type": "string"]],
            "required": ["title"],
        ],
    ]
}
