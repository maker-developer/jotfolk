import Foundation
import SwiftData
import JotfolkCore

// Jot putting the library in order: folders, looks, favorites, places, copies, the Trash, and
// late to-dos over the next days. What pages say is never touched, and each card's Undo puts
// back only what that call changed.

extension AssistantTools {
    /// The app's jars of gouache, by the names an icon keeps.
    nonisolated static let paints = ["sky", "sea", "leaf", "honey", "coral", "rose", "plum", "slate", "mint", "brick", "cocoa", "night"]
    /// What Jot can print on a folder; a photo is the person's to choose.
    nonisolated static let patterns: [FolderPattern] = [.dots, .stripes, .waves, .checks]

    /// Runs a call that stops at its first wrong argument, before changing anything.
    func trying(_ work: () throws -> Outcome) -> Outcome {
        do {
            return try work()
        } catch let failure as ToolFailure {
            return Outcome(response: failure.response)
        } catch {
            return Outcome(response: ["error": .string(error.localizedDescription)])
        }
    }

    /// A page to arrange: any but a row, which stays in its database.
    private func arrangeable(_ reference: String?) throws -> Page {
        guard let page = findPage(reference) else { throw ToolFailure("No page matches “\(reference ?? "")”.") }
        guard page.kind != .row else { throw ToolFailure("“\(page.title)” is a database row; it stays in its database.") }
        return page
    }

    /// The page something new goes in; `nil` is the top level.
    func parentPage(_ args: JSONValue) throws -> Page? {
        guard let reference = args["parent"]?.stringValue, !reference.isEmpty else { return nil }
        guard let page = findPage(reference) else { throw ToolFailure("No parent page matches that id or title.") }
        guard page.kind == .document else { throw ToolFailure("Pages can only go inside a regular page, not a database or its rows.") }
        return page
    }

    /// Refuses a second page of the same name in the same place.
    func refuseTwin(of title: String, in parent: Page?) throws {
        let siblings = parent?.visibleChildren ?? documentPages().filter { $0.parent == nil }
        if let twin = siblings.first(where: { Self.fold($0.title) == Self.fold(title) }) {
            throw ToolFailure("“\(twin.title)” already exists here (\(twin.uuid.uuidString)). Use that one, or another title.")
        }
    }

    /// A place to keep pages in, as the app shows it: made as a folder, or with pages inside.
    func isFolder(_ page: Page) -> Bool {
        guard page.kind == .document, PageMark(page.icon).isFolder || page.visibleChildren.contains(where: { $0.kind != .row }) else { return false }
        return !repository.isProjectRoot(page)
    }

    // MARK: Folders and looks

    func makeFolder(_ args: JSONValue) -> Outcome {
        trying {
            let title = (args["title"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw ToolFailure("A title is needed.") }
            let parent = try parentPage(args)
            let pages = repository.topmost(try pageList(args["pages"]).map { try arrangeable($0) })
            if let parent, pages.contains(where: { $0.contains(parent) }) { throw ToolFailure("A page can't go in a folder that is inside it.") }
            try refuseTwin(of: title, in: parent)
            var mark = PageMark(isFolder: true)
            try setMark(&mark, args)

            var memory = ChangeMemory(action: .folder)
            memory.pages = pages.map { .init(id: $0.uuid, place: place($0)) }
            let folder = repository.createPage(title: String(title.prefix(200)), icon: mark.icon, parent: parent)
            try repository.place(pages, in: folder)
            let change = AssistantChange(
                kind: .arrangedPages, pageID: folder.uuid, pageTitle: folder.title, detail: String(pages.count),
                createdPageIDs: [folder.uuid], memory: memory
            )
            return Outcome(response: [
                "folder_id": .string(folder.uuid.uuidString),
                "path": .string(path(of: folder)),
                "pages_inside": .number(Double(folder.visibleChildren.count)),
            ], change: change)
        }
    }

    func setLook(_ args: JSONValue) -> Outcome {
        trying {
            let page = try arrangeable(args["page"]?.stringValue)
            var mark = PageMark(page.icon)
            if let pattern = args["pattern"]?.stringValue, !pattern.isEmpty, !isFolder(page) {
                throw ToolFailure("Only a folder has a pattern, and “\(page.title)” isn't one.")
            }
            try setMark(&mark, args)
            guard ["color", "icon", "pattern"].contains(where: { args[$0]?.stringValue != nil }) else {
                throw ToolFailure("Give a color, an icon or a pattern.")
            }
            var response: [String: JSONValue] = ["page_id": .string(page.uuid.uuidString), "title": .string(page.title)]
            if let paint = mark.paint { response["color"] = .string(paint) }
            if let sign = mark.sign { response["icon"] = .string(sign) }
            if let pattern = mark.pattern { response["pattern"] = .string(pattern.rawValue) }
            guard mark.icon != page.icon else {
                response["note"] = "It already looked like that."
                return Outcome(response: .object(response))
            }
            var memory = ChangeMemory(action: .look)
            memory.pages = [.init(id: page.uuid, look: .init(icon: page.icon))]
            // How it looks isn't what it says: its date stays.
            page.icon = mark.icon
            let detail = ["color", "icon", "pattern"].compactMap { args[$0]?.stringValue }.filter { !$0.isEmpty }.joined(separator: " · ")
            return Outcome(response: .object(response), change: AssistantChange(
                kind: .arrangedPages, pageID: page.uuid, pageTitle: page.title, detail: detail, memory: memory
            ))
        }
    }

    /// Puts the color, icon and pattern a call gives on a mark; an empty one takes it off.
    private func setMark(_ mark: inout PageMark, _ args: JSONValue) throws {
        if let color = args["color"]?.stringValue?.lowercased() {
            guard color.isEmpty || Self.paints.contains(color) else { throw ToolFailure("Color must be one of: \(Self.paints.joined(separator: ", ")).") }
            mark.paint = color.isEmpty ? nil : color
        }
        if let icon = args["icon"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) {
            // These mean something else where a page keeps its icon.
            let isPlain = icon.count <= 40 && icon != "folder" && !icon.contains { $0 == "/" || $0 == "#" || $0.isWhitespace }
            guard icon.isEmpty || (isPlain && (!icon.allSatisfy(\.isASCII) || knowsIcon(icon))) else {
                throw ToolFailure("No icon “\(icon)”. Use one emoji, or a name like: \(Self.someIcons).")
            }
            mark.sign = icon.isEmpty ? nil : icon
        }
        if let name = args["pattern"]?.stringValue?.lowercased() {
            let pattern = Self.patterns.first { $0.rawValue == name }
            guard name.isEmpty || pattern != nil else { throw ToolFailure("Pattern must be one of: \(Self.patterns.map(\.rawValue).joined(separator: ", ")).") }
            mark.pattern = pattern
        }
    }

    nonisolated static let someIcons = "book, brain, briefcase, calendar, file-text, flag, globe, graduation-cap, heart, leaf, list-todo, star, target"

    func setFavorite(_ args: JSONValue) -> Outcome {
        trying {
            let page = try arrangeable(args["page"]?.stringValue)
            guard let isOn = args["on"]?.boolValue else { throw ToolFailure("Say on: true or false.") }
            var response: [String: JSONValue] = ["page_id": .string(page.uuid.uuidString), "title": .string(page.title), "favorite": .bool(isOn)]
            guard page.isFavorite != isOn else {
                response["note"] = "It already was like that."
                return Outcome(response: .object(response))
            }
            var memory = ChangeMemory(action: isOn ? .favorite : .unfavorite)
            memory.pages = [.init(id: page.uuid, isFavorite: page.isFavorite)]
            repository.setFavorite(page, isOn)
            return Outcome(response: .object(response), change: AssistantChange(
                kind: .arrangedPages, pageID: page.uuid, pageTitle: page.title, memory: memory
            ))
        }
    }

    // MARK: Order and copies

    func placePage(_ args: JSONValue) -> Outcome {
        trying {
            let page = try arrangeable(args["page"]?.stringValue)
            let isBefore = !(args["before"]?.stringValue ?? "").isEmpty
            let reference = isBefore ? args["before"]?.stringValue : args["after"]?.stringValue
            guard let reference, !reference.isEmpty else { throw ToolFailure("Say before or after which page.") }
            let beside = try arrangeable(reference)
            guard beside.uuid != page.uuid else { throw ToolFailure("A page can't go beside itself.") }
            let parent = beside.parent
            let line = (parent?.visibleChildren ?? repository.rootPages()).filter { $0.uuid != page.uuid }
            var next: Page? = beside
            if !isBefore {
                next = line.firstIndex { $0.uuid == beside.uuid }.flatMap { $0 + 1 < line.count ? line[$0 + 1] : nil }
            }
            var memory = ChangeMemory(action: .order)
            memory.pages = [.init(id: page.uuid, place: place(page))]
            do {
                let keys = try repository.place([page], in: parent, before: next)
                memory.siblings = keys.map { .init(id: $0.key, place: .init(parent: parent?.uuid, sortKey: $0.value)) }
            } catch {
                throw ToolFailure("A page can't go inside itself or one of its subpages.")
            }
            let order = (parent?.visibleChildren ?? repository.rootPages()).prefix(40).map { JSONValue.string($0.title) }
            return Outcome(response: [
                "page_id": .string(page.uuid.uuidString),
                "path": .string(path(of: page)),
                "order": .array(order),
            ], change: AssistantChange(kind: .arrangedPages, pageID: page.uuid, pageTitle: page.title, detail: beside.title, memory: memory))
        }
    }

    func duplicatePage(_ args: JSONValue) -> Outcome {
        trying {
            let page = try arrangeable(args["page"]?.stringValue)
            guard page.kind == .document else { throw ToolFailure("Databases can't be copied.") }
            let copy = repository.duplicate(page, title: freeTitle(like: page))
            let all = subtree(copy)
            var response: [String: JSONValue] = [
                "page_id": .string(copy.uuid.uuidString),
                "path": .string(path(of: copy)),
                "subpages": .number(Double(all.count - 1)),
            ]
            if subtree(page).contains(where: { $0.kind == .database && !$0.isTrashed }) {
                response["note"] = "The databases inside weren't copied. Say so."
            }
            return Outcome(response: .object(response), change: AssistantChange(
                kind: .arrangedPages, pageID: copy.uuid, pageTitle: copy.title, detail: page.title,
                createdPageIDs: all.map(\.uuid), memory: ChangeMemory(action: .duplicate)
            ))
        }
    }

    /// "Notes 2", or the next number nobody beside it has.
    private func freeTitle(like page: Page) -> String {
        let taken = Set((page.parent?.visibleChildren ?? repository.rootPages()).map { Self.fold($0.title) })
        var number = 2
        while taken.contains(Self.fold("\(page.title) \(number)")) { number += 1 }
        return "\(page.title) \(number)".trimmingCharacters(in: .whitespaces)
    }

    /// A page and everything under it, those in the Trash included.
    func subtree(_ page: Page) -> [Page] {
        [page] + (page.children ?? []).flatMap(subtree)
    }

    // MARK: The Trash

    /// What can be brought back: pages put in the Trash themselves, and rows of live databases.
    private func trashed() -> [Page] {
        repository.trashedRoots().filter { $0.kind != .row || $0.rowOf?.hostPage?.isTrashed == false }
    }

    func findTrashed(_ reference: String?) -> Result<Page, ToolFailure> {
        let reference = (reference ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let pages = trashed()
        if let id = UUID(uuidString: reference) {
            return pages.first { $0.uuid == id }.map(Result.success) ?? .failure(ToolFailure("No page in the Trash has that id. Use list_trash."))
        }
        let found = pages.filter { Self.fold($0.title) == Self.fold(reference) }
        guard found.count < 2 else {
            return .failure(ToolFailure("Several pages in the Trash are called that; call again with one of these ids.", candidates: found.prefix(8).map(trashEntry)))
        }
        return found.first.map(Result.success) ?? .failure(ToolFailure("Nothing in the Trash is called “\(reference)”. Use list_trash."))
    }

    private func trashEntry(_ page: Page) -> JSONValue {
        let since = DueDay(page.trashedAt ?? now, calendar: calendar)
        var entry: [String: JSONValue] = ["id": .string(page.uuid.uuidString), "title": .string(page.title), "since": .string(since.string)]
        if let database = page.rowOf?.hostPage { entry["row_of"] = .string(database.title) }
        let subpages = subtree(page).count - 1
        if subpages > 0 { entry["subpages"] = .number(Double(subpages)) }
        return .object(entry)
    }

    func listTrash() -> Outcome {
        let pages = trashed()
        var response: [String: JSONValue] = ["trash": .array(pages.prefix(60).map(trashEntry)), "kept_days": 30]
        if pages.count > 60 { response["left_out"] = .number(Double(pages.count - 60)) }
        return Outcome(response: .object(response))
    }

    func restorePage(_ args: JSONValue) -> Outcome {
        trying {
            let page = try findTrashed(args["page"]?.stringValue).get()
            var memory = ChangeMemory(action: .restore)
            memory.pages = [.init(id: page.uuid, place: place(page), trash: page.trashedAt.map { .init(since: $0, editedAt: page.updatedAt) })]
            repository.restore(page)
            let home = page.parent ?? page.rowOf?.hostPage
            return Outcome(response: ["page_id": .string(page.uuid.uuidString), "path": .string(path(of: page))], change: AssistantChange(
                kind: .arrangedPages, pageID: page.uuid, pageTitle: page.title, detail: home?.title ?? "", memory: memory
            ))
        }
    }

    // MARK: Undo

    private func place(_ page: Page) -> ChangeMemory.Place {
        .init(parent: page.parent?.uuid, sortKey: page.sortKey)
    }

    /// Puts pages back as they were in what the call changed, and takes away what it made. A
    /// folder where something else was put since stays, with that in it.
    func undoArranging(_ change: AssistantChange) -> Set<UUID> {
        guard let memory = change.memory else { return [] }
        var gone = Set<UUID>()
        for before in memory.siblings {
            // One moved elsewhere since keeps its new place.
            guard let page = repository.page(with: before.id), let place = before.place, page.parent?.uuid == place.parent else { continue }
            page.sortKey = place.sortKey
        }
        // What went to the Trash comes back first: something of it can have been put elsewhere.
        for page in (memory.trashed ?? []).compactMap({ repository.page(with: $0) }) where page.isTrashed { repository.restore(page) }
        for before in memory.edits ?? [] {
            guard let page = repository.page(with: before.id) else { continue }
            repository.revert(before.edit, in: page)
            edits.forget(page.uuid)
        }
        for before in memory.pages {
            guard let page = repository.page(with: before.id) else { continue }
            if let title = before.title { repository.rename(page, to: title) }
            if let look = before.look { page.icon = look.icon }
            if before.gotCover == true { takeBackCover(page, before) }
            if let isFavorite = before.isFavorite { page.isFavorite = isFavorite }
            if let trash = before.trash {
                let going = subtree(page).filter { $0.trashedAt == nil }
                for node in going { node.trashedAt = trash.since }
                page.updatedAt = trash.editedAt
                gone.formUnion(going.map(\.uuid))
            }
            // Once in the Trash again, it can go back under a parent that is there too.
            if let place = before.place { putBack(page, in: place) }
        }
        if let view = memory.view { undoView(view) }
        // A copy goes with all that's under it; the parts of a page are each one of them.
        for page in change.createdPageIDs.prefix(memory.action == .split ? .max : 1).compactMap(repository.page(with:)) {
            if memory.action == .folder, !(page.children ?? []).isEmpty || !repository.hasNoContent(page) { continue }
            gone.formUnion(subtree(page).map(\.uuid))
            repository.deletePermanently(page)
        }
        return gone
    }

    /// Back under its old parent, or at the top level when that is gone.
    private func putBack(_ page: Page, in place: ChangeMemory.Place) {
        let parent = place.parent.flatMap(repository.page(with:))
        let isWelcome = parent.map { ($0.trashedAt == nil || page.isTrashed) && !page.contains($0) } ?? true
        page.parent = isWelcome ? parent : nil
        page.sortKey = place.sortKey
    }

    // MARK: The tree

    /// What a page is, in a word.
    func kindWord(_ page: Page) -> String {
        if page.kind == .database { return "database" }
        if repository.isProjectRoot(page) { return "project" }
        if isFolder(page) { return "folder" }
        if repository.fileType(of: page) != nil { return "file" }
        let blocks = page.blocks ?? []
        if page.deckBlock != nil { return "presentation" }
        if page.paperBlock != nil { return "document" }
        let holdsSheet = blocks.contains { $0.type == .sheet }
        return holdsSheet && (blocks.count == 1 || PageMark(page.icon).sign == Self.sheetIcon) ? "spreadsheet" : "page"
    }

    nonisolated static let libraryKinds = ["folder", "page", "document", "presentation", "database", "spreadsheet", "project", "file"]
    static let maxLibraryLines = 120

    func listLibrary(_ args: JSONValue) -> Outcome {
        trying {
            var inside = projectPage
            if let reference = args["inside"]?.stringValue, !reference.isEmpty {
                guard let page = findPage(reference) else { throw ToolFailure("No page matches “\(reference)”.") }
                inside = page
            }
            let kind = (args["kind"]?.stringValue ?? "").lowercased()
            guard kind.isEmpty || Self.libraryKinds.contains(kind) else {
                throw ToolFailure("Kind must be one of: \(Self.libraryKinds.joined(separator: ", ")).")
            }
            let onlyFavorites = args["favorites"]?.boolValue ?? false
            let roots = (inside.map(\.visibleChildren) ?? repository.rootPages()).filter { $0.kind != .row }
            let isTree = kind.isEmpty && !onlyFavorites
            // Level by level, so what is left out is the deepest.
            var found: [Page] = []
            var level = roots
            while !level.isEmpty {
                found += level.filter { (kind.isEmpty || kindWord($0) == kind) && (!onlyFavorites || $0.isFavorite) }
                level = level.flatMap { $0.visibleChildren.filter { $0.kind != .row } }
            }
            let shown = Array(found.prefix(Self.maxLibraryLines))
            let lines = isTree
                ? treeLines(roots, among: Set(shown.map(\.uuid)))
                : shown.map { libraryLine($0, name: path(of: $0)) }
            var response: [String: JSONValue] = ["library": .string(lines.isEmpty ? "(nothing)" : lines.joined(separator: "\n"))]
            if let inside { response["inside"] = .string(path(of: inside)) }
            if found.count > shown.count {
                response["left_out"] = .number(Double(found.count - shown.count))
                response["note"] = "Pass inside with a folder's id to see the rest."
            }
            return Outcome(response: .object(response))
        }
    }

    /// Those of the pages that are shown, each with what is in it under it, further in.
    private func treeLines(_ pages: [Page], among shown: Set<UUID>, depth: Int = 0) -> [String] {
        pages.filter { shown.contains($0.uuid) }.flatMap { page in
            [String(repeating: "  ", count: depth) + libraryLine(page, name: page.title)]
                + treeLines(page.visibleChildren, among: shown, depth: depth + 1)
        }
    }

    /// "Medicina (folder, honey, favorite) id".
    private func libraryLine(_ page: Page, name: String) -> String {
        let about = [kindWord(page), PageMark(page.icon).paint, page.isFavorite ? "favorite" : nil].compactMap { $0 }
        return "\(name.isEmpty ? "Untitled" : name) (\(about.joined(separator: ", "))) \(page.uuid.uuidString)"
    }

    // MARK: Late to-dos

    private func openTasks() -> [Block] {
        let todo = BlockType.todo.rawValue
        let blocks = (try? repository.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == todo && !$0.isChecked }))) ?? []
        return blocks.filter { block in block.dueDay != nil && block.page.map { !$0.isTrashed && !$0.isTemplate } == true }
    }

    /// Open to-dos from days gone, the oldest first, in pages that may be changed (and in the
    /// job's project, when it has one).
    func lateTasks() -> [Block] {
        openTasks()
            .filter { block in
                guard let page = block.page, let due = block.dueDay, due < today else { return false }
                return canEdit(page) && (projectPage.map { isInProject(page, project: $0) } ?? true)
            }
            .sorted { a, b in
                let end = ReminderTime(hour: 23, minute: 59)
                return (a.dueDay ?? today, a.reminderTime ?? end, a.page?.title ?? "", a.sortKey) < (b.dueDay ?? today, b.reminderTime ?? end, b.page?.title ?? "", b.sortKey)
            }
    }

    func spreadLate() -> Outcome {
        let late = lateTasks()
        guard let first = late.first?.page else { return Outcome(response: ["moved": 0, "note": "No to-do is late."]) }
        let load = Dictionary(grouping: openTasks().compactMap(\.dueDay), by: { $0 }).mapValues(\.count)
        let days = LateSpread.days(for: late.count, load: load, today: today, calendar: calendar)
        var memory = ChangeMemory(action: .spread)
        memory.tasks = late.map { .init(id: $0.uuid, due: $0.dueDay?.string) }
        for (block, day) in zip(late, days) { repository.setDue(block, day) }
        var response: [String: JSONValue] = [
            "moved": .number(Double(late.count)),
            "tasks": .array(late.prefix(60).map { block in
                ["id": .string(block.uuid.uuidString), "text": .string(block.plainText), "due": .string(block.dueDay?.string ?? "")]
            }),
        ]
        let silent = late.filter { passedReminderNote($0) != nil }.map(\.plainText)
        if !silent.isEmpty { response["warning"] = .string("Their reminder is already past today, so it won't ring: \(silent.prefix(10).joined(separator: ", ")).") }
        return Outcome(response: .object(response), change: AssistantChange(
            kind: .plannedTasks, pageID: first.uuid, pageTitle: first.title, detail: String(late.count), memory: memory
        ))
    }

    func undoPlanning(_ change: AssistantChange) {
        for before in change.memory?.tasks ?? [] {
            if let block = block(with: before.id) { repository.setDue(block, before.due.flatMap(DueDay.init(string:))) }
        }
    }

    // MARK: Declarations

    nonisolated private static let colorSchema: JSONValue = ["type": "string", "enum": .array(paints.map(JSONValue.string))]
    nonisolated private static let iconSchema: JSONValue = ["type": "string", "description": .string("An emoji or an icon's name: \(someIcons)…")]
    nonisolated private static let patternSchema: JSONValue = ["type": "string", "enum": .array(patterns.map { .string($0.rawValue) })]
    nonisolated private static let pageSchema: JSONValue = ["type": "string", "description": "The page id."]

    nonisolated static let libraryDeclarations: [JSONValue] = [
        [
            "name": "list_library",
            "description": "Lists the pages there are, as a tree with their ids. With kind or favorites, only those, by path.",
            "parameters": [
                "type": "object",
                "properties": [
                    "inside": ["type": "string", "description": "A page id, to see only what is in it."],
                    "kind": ["type": "string", "enum": .array(libraryKinds.map(JSONValue.string))],
                    "favorites": ["type": "boolean"],
                ],
            ],
        ],
        [
            "name": "make_folder",
            "description": "Makes a folder and moves the pages given into it.",
            "parameters": [
                "type": "object",
                "properties": [
                    "title": ["type": "string"],
                    "parent": ["type": "string", "description": "Page id; omit for the top level."],
                    "color": colorSchema,
                    "icon": iconSchema,
                    "pattern": patternSchema,
                    "pages": ["type": "array", "items": ["type": "string"], "description": "Ids of the pages to put in it."],
                ],
                "required": ["title"],
            ],
        ],
        [
            "name": "set_look",
            "description": "Changes a page's or folder's color, icon or pattern (folders only). An empty string takes one off.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": pageSchema,
                    "color": ["type": "string", "description": .string(paints.joined(separator: ", "))],
                    "icon": ["type": "string", "description": "An emoji or an icon's name, as in make_folder."],
                    "pattern": ["type": "string", "description": .string(patterns.map(\.rawValue).joined(separator: ", "))],
                ],
                "required": ["page"],
            ],
        ],
        [
            "name": "set_favorite",
            "description": "Adds a page to Favorites or takes it out.",
            "parameters": [
                "type": "object",
                "properties": ["page": pageSchema, "on": ["type": "boolean"]],
                "required": ["page", "on"],
            ],
        ],
        [
            "name": "place_page",
            "description": "Puts a page right before or after another one, in that one's folder. For the end of a folder, move_page.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": pageSchema,
                    "before": ["type": "string", "description": "Id of the page it goes before."],
                    "after": ["type": "string", "description": "Or the one it goes after."],
                ],
                "required": ["page"],
            ],
        ],
        [
            "name": "duplicate_page",
            "description": "Copies a page with its subpages, right after it. Databases aren't copied.",
            "parameters": ["type": "object", "properties": ["page": pageSchema], "required": ["page"]],
        ],
        [
            "name": "list_trash",
            "description": "Lists what is in the Trash, with ids.",
            "parameters": ["type": "object", "properties": [:]],
        ],
        [
            "name": "restore_page",
            "description": "Brings a page back from the Trash, with its subpages.",
            "parameters": [
                "type": "object",
                "properties": ["page": ["type": "string", "description": "Its id from list_trash, or its exact title."]],
                "required": ["page"],
            ],
        ],
        [
            "name": "spread_late",
            "description": "Moves every overdue to-do to one of the next five days, filling the lightest days first. The app asks the person first.",
            "parameters": ["type": "object", "properties": [:]],
        ],
    ]
}
