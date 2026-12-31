import Foundation
import SwiftData
import JotfolkCore

// Where the assistant is working, for its cursor: the exact page, block, row, day or to-do a call
// is about to act on, and the ones it changed. Only what is really there is named; a call that
// can't be placed has no places.

extension AssistantTools {
    // MARK: Before

    /// Where a call is about to act, before it runs.
    public func places(before name: String, _ args: JSONValue) -> [AgentPlace] {
        let args = settled(name, args)
        let page = findPage(args["page"]?.stringValue)
        switch name {
        case "trash_page": return pagesToTrash(args).prefix(6).map(place(of:))
        case "read_page", "rename_page", "set_look", "set_favorite", "duplicate_page":
            return page.map { [place(of: $0)] } ?? []
        case "move_page":
            guard let page else { return [] }
            return [place(of: page)] + parentPlaces(args)
        case "place_page":
            let beside = findPage(args["before"]?.stringValue) ?? findPage(args["after"]?.stringValue)
            return [page, beside].compactMap { $0 }.map(place(of:))
        case "create_page", "make_folder", "make_spreadsheet", Self.documentTool, Self.deckTool:
            return parentPlaces(args)
        case Self.boardTool:
            return growsBoard(name, args) ? page.map { [place(of: $0)] } ?? [] : parentPlaces(args)
        case "save_link":
            return webPlaces(args) + parentPlaces(args)
        case "create_database":
            guard let host = args["in_page"]?.stringValue, !host.isEmpty else { return parentPlaces(args) }
            return databaseHost(host).map { [.end(of: $0.uuid)] } ?? []
        case "list_library":
            guard let inside = args["inside"]?.stringValue, !inside.isEmpty else { return [.projects] }
            return findPage(inside).map { [place(of: $0)] } ?? []
        case "restore_page":
            guard case .success(let page) = findTrashed(args["page"]?.stringValue) else { return [] }
            return [home(of: page)]
        case "search_web", "read_link":
            return webPlaces(args)
        default:
            return blockPlaces(before: name, args) ?? taskPlaces(before: name, args) ?? otherPlaces(before: name, args)
        }
    }

    /// The tools that point at a page's blocks; `nil` for any other.
    private func blockPlaces(before name: String, _ args: JSONValue) -> [AgentPlace]? {
        let reference = args["page"]?.stringValue ?? ""
        let page = reference.isEmpty ? openPage : findPage(reference)
        func references(_ key: String) -> [String] { (args[key]?.arrayValue ?? []).compactMap(\.stringValue) }
        func at(_ blocks: [Block]) -> [AgentPlace] { page.map { page in blocks.map { .block($0.uuid, in: page.uuid) } } ?? [] }
        switch name {
        case "add_blocks", Self.placeImageTool:
            return page.map { [.end(of: $0.uuid)] } ?? []
        case "write_page", Self.paperTool:
            return page.map { [place(of: $0)] } ?? []
        case Self.slidesTool:
            guard let page else { return [] }
            let slides = page.slideBlocks
            let named = ((args["slides"]?.arrayValue ?? []).compactMap { $0["slide"]?.intValue ?? $0["after"]?.intValue } + (args["remove"]?.arrayValue ?? []).compactMap(\.intValue)).filter { slides.indices.contains($0 - 1) }
            return named.isEmpty ? [place(of: page)] : at(named.prefix(6).map { slides[$0 - 1] })
        case "edit_block":
            return at(page.flatMap { try? [resolve(args["block"]?.stringValue, in: $0)] } ?? [])
        case "insert_blocks":
            guard let page, let anchor = try? anchor(args["after"]?.stringValue, in: page) as Block?? else { return [] }
            return anchor.map { at([$0]) } ?? [place(of: page)]
        case "delete_blocks":
            return at(page.flatMap { try? resolveAll(references("blocks"), in: $0) } ?? [])
        case "move_blocks":
            guard let page, let moving = try? resolveAll(references("blocks"), in: page) else { return [] }
            let anchor = (try? anchor(args["after"]?.stringValue, in: page)) ?? nil
            return at(moving + [anchor].compactMap { $0 })
        case "replace_text":
            let find = args["find"]?.stringValue ?? ""
            guard let page, !find.isEmpty else { return [] }
            let found = page.orderedBlocks.filter {
                (Self.textTypes.contains($0.type) || $0.type == .code) && !TextFind.ranges(of: find, in: $0.plainText).isEmpty
            }
            return at(args["all"]?.boolValue == false ? Array(found.prefix(1)) : found)
        case EditReview.tool:
            return at((args["suggestions"]?.arrayValue ?? []).compactMap { value in
                page.flatMap { try? resolve(value["block"]?.stringValue, in: $0) }
            })
        case "read_sheet", "write_cells", "add_chart":
            return sheetBlock(args).map { [.block($0.block.uuid, in: $0.page.uuid)] } ?? []
        default:
            return nil
        }
    }

    /// The tools that point at to-dos and days; `nil` for any other.
    private func taskPlaces(before name: String, _ args: JSONValue) -> [AgentPlace]? {
        switch name {
        case "list_tasks":
            return [args["from"]?.stringValue.flatMap(DueDay.init(string:)).map(AgentPlace.day) ?? .calendar]
        case "create_task":
            if let day = plannedDay(args) { return [.day(day)] }
            if let page = taskPage(args) { return [.end(of: page.uuid)] }
            // Without a page for it, one is made at the top level.
            return (args["page"]?.stringValue ?? "").isEmpty ? [.projects] : []
        case "update_task":
            guard case .success(let block) = findTask(args["task"]?.stringValue, page: args["page"]?.stringValue) else { return [] }
            let day = args["due"]?.stringValue.flatMap(DueDay.init(string:))
            return [place(ofTask: block), day.flatMap { $0 == block.dueDay ? nil : .day($0) }].compactMap { $0 }
        case "spread_late":
            return lateTasks().compactMap(place(ofTask:))
        default:
            return nil
        }
    }

    private func otherPlaces(before name: String, _ args: JSONValue) -> [AgentPlace] {
        switch name {
        case "add_rows":
            return findDatabase(args["database"]?.stringValue).map { [.end(of: $0.uuid)] } ?? []
        case "update_rows":
            guard let page = findDatabase(args["database"]?.stringValue), let database = page.database else { return [] }
            return (args["rows"]?.arrayValue ?? []).compactMap { findRow($0["row"]?.stringValue ?? "", in: database) }
                .map { .row($0.uuid, in: page.uuid) }
        case "add_property", "set_view", "delete_rows", "rename_property":
            return findDatabase(args["database"]?.stringValue).map { [.page($0.uuid)] } ?? []
        case "project_tree", Self.checkWebTool:
            return resolveProject(args).map { [place(of: $0)] } ?? []
        case "read_file":
            return existingFile(args).map { [place(of: $0)] } ?? []
        case "write_file":
            return (existingFile(args).map(place(of:)) ?? resolveProject(args).map { .folder($0.uuid) }).map { [$0] } ?? []
        case JotDocument.tool:
            return documentPlace(args["document"]?.stringValue ?? "").map { [$0] } ?? []
        default:
            return AssistantPermission.effect(ofTool: name) == .ask ? [.chat] : []
        }
    }

    // MARK: After

    /// What a call really made or changed, in order: a page and then its new blocks one by one,
    /// rows, or to-dos on their days. Nothing for a call that failed or only read.
    public func places(after outcome: Outcome, of name: String, _ args: JSONValue) -> [AgentPlace] {
        guard let change = outcome.change else { return [] }
        let page = repository.page(with: change.pageID)
        switch change.kind {
        case .createdPage:
            guard let page else { return [] }
            // A look over the slides, and back to the first: that's where they'll begin.
            if page.deckBlock != nil {
                let slides = page.slideBlocks.map { AgentPlace.block($0.uuid, in: page.uuid) }
                return [place(of: page)] + slides.dropFirst().prefix(2) + slides.prefix(1)
            }
            // A database shown in a page is where that page shows it.
            let shown = change.createdBlockIDs.compactMap(place(ofBlock:))
            let rows = (change.database?.addedRows ?? []).map { AgentPlace.row($0, in: page.uuid) }
            return [place(of: page)] + shown + rows + page.orderedBlocks.map { .block($0.uuid, in: page.uuid) }
        case .addedBlocks:
            return change.createdBlockIDs.compactMap(place(ofBlock:))
        case .addedTask, .updatedTask:
            let id = change.blockID ?? change.createdBlockIDs.first
            return [id.flatMap(block(with:)).flatMap(place(ofTask:))].compactMap { $0 }
        case .plannedTasks:
            return (change.memory?.tasks ?? []).compactMap { block(with: $0.id).flatMap(place(ofTask:)) }
        case .trashedPage:
            return page.map { [home(of: $0)] } ?? []
        case .movedPage:
            return page.map { [home(of: $0), place(of: $0)] } ?? []
        case .editedPage:
            let changed = (outcome.touched.isEmpty ? outcome.written : outcome.touched).compactMap(place(ofBlock:))
            return changed.isEmpty ? page.map { [place(of: $0)] } ?? [] : changed
        case .editedDatabase:
            let rows = outcome.touched.map { AgentPlace.row($0, in: change.pageID) }
            return rows.isEmpty && page != nil ? [.page(change.pageID)] : rows
        case .editedSheet:
            return [change.blockID.flatMap(place(ofBlock:))].compactMap { $0 }
        case .renamedPage, .arrangedPages:
            return page.map { [place(of: $0)] } ?? []
        }
    }

    // MARK: One thing's place

    /// A page as it opens: a folder as a folder, any other by its title.
    private func place(of page: Page) -> AgentPlace {
        isFolder(page) ? .folder(page.uuid) : .page(page.uuid)
    }

    /// Where a page is kept: its folder, or the top level.
    private func home(of page: Page) -> AgentPlace {
        page.parent.flatMap { $0.isTrashed ? nil : .folder($0.uuid) } ?? .projects
    }

    /// Where a new page goes; none when the parent it names doesn't exist.
    private func parentPlaces(_ args: JSONValue) -> [AgentPlace] {
        guard let reference = args["parent"]?.stringValue, !reference.isEmpty else { return [.projects] }
        return findPage(reference).map { [.folder($0.uuid)] } ?? []
    }

    private func place(ofBlock id: UUID) -> AgentPlace? {
        block(with: id)?.page.map { .block(id, in: $0.uuid) }
    }

    /// A to-do on its day, or in its page when it has none.
    private func place(ofTask block: Block) -> AgentPlace? {
        block.dueDay.map { .task(block.uuid, on: $0) } ?? block.page.map { .block(block.uuid, in: $0.uuid) }
    }

    private func webPlaces(_ args: JSONValue) -> [AgentPlace] {
        [.web(args["url"]?.stringValue ?? "")]
    }

    /// The block that shows a PDF or photo, in the page it is in.
    private func documentPlace(_ reference: String) -> AgentPlace? {
        guard let id = documentSource(reference)?.id else { return nil }
        let assets = (try? repository.context.fetch(FetchDescriptor<Asset>(predicate: #Predicate { $0.uuid == id }))) ?? []
        return assets.first?.blocks?.first { $0.page.map { !$0.isTrashed } == true }.flatMap { place(ofBlock: $0.uuid) }
    }

    /// The day a new to-do will have: the one given, or the one its time or repeat gives it.
    private func plannedDay(_ args: JSONValue) -> DueDay? {
        if let due = args["due"]?.stringValue, !due.isEmpty { return DueDay(string: due) }
        if let time = args["reminder"]?.stringValue.flatMap(ReminderTime.init(string:)) { return firstDay(for: time) }
        let word = args["repeat"]?.stringValue ?? ""
        guard let rule = Self.repeatRule(word) else { return nil }
        return ["weekly", "monthly"].contains(word.lowercased()) ? today : rule.first(onOrAfter: today, calendar: calendar)
    }
}
