import Foundation
import SwiftData
import JotfolkCore

/// What one action of the assistant created, so its card can open the result and undo it.
/// Undo only removes what the assistant itself created; it never touches other content.
public struct AssistantChange: Hashable, Sendable, Identifiable {
    public enum Kind: String, Hashable, Sendable {
        /// A new page (with its blocks).
        case createdPage
        /// Blocks added at the end of an existing page.
        case addedBlocks
        /// One to-do added to a page.
        case addedTask
        /// An existing to-do checked off, reopened, renamed or moved to another day.
        case updatedTask
        /// A page moved to the Trash, with its subpages.
        case trashedPage
        /// A page given a new title.
        case renamedPage
        /// A page moved under another page, or to the top level.
        case movedPage
    }

    public let id: UUID
    public var kind: Kind
    /// The page to open from the card.
    public var pageID: UUID
    public var pageTitle: String
    /// The to-do's text, or the number of blocks added, for the card's second line.
    public var detail: String
    public var due: DueDay?
    public var reminder: ReminderTime?
    public var createdPageIDs: [UUID]
    public var createdBlockIDs: [UUID]
    /// For `updatedTask`: the to-do and how it was before, to put it back.
    public var blockID: UUID?
    public var previous: TaskSnapshot?
    /// For `renamedPage`: the title before.
    public var previousTitle: String?
    /// For `movedPage`: where the page was (`nil` parent = top level) and its place there.
    public var previousParentID: UUID?
    public var previousSortKey: String?

    public init(
        id: UUID = UUID(),
        kind: Kind,
        pageID: UUID,
        pageTitle: String,
        detail: String = "",
        due: DueDay? = nil,
        reminder: ReminderTime? = nil,
        createdPageIDs: [UUID] = [],
        createdBlockIDs: [UUID] = [],
        blockID: UUID? = nil,
        previous: TaskSnapshot? = nil,
        previousTitle: String? = nil,
        previousParentID: UUID? = nil,
        previousSortKey: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.pageID = pageID
        self.pageTitle = pageTitle
        self.detail = detail
        self.due = due
        self.reminder = reminder
        self.createdPageIDs = createdPageIDs
        self.createdBlockIDs = createdBlockIDs
        self.blockID = blockID
        self.previous = previous
        self.previousTitle = previousTitle
        self.previousParentID = previousParentID
        self.previousSortKey = previousSortKey
    }
}

/// A to-do as it was before Jot changed it, stored in the forms the block keeps.
public struct TaskSnapshot: Codable, Hashable, Sendable {
    public var text: String
    public var isChecked: Bool
    public var due: String?
    public var reminder: String?
    public var repeatRule: String?

    public init(text: String, isChecked: Bool, due: String? = nil, reminder: String? = nil, repeatRule: String? = nil) {
        self.text = text
        self.isChecked = isChecked
        self.due = due
        self.reminder = reminder
        self.repeatRule = repeatRule
    }
}

/// The tools the assistant can call: search and read notes, list to-dos, and create pages,
/// blocks and to-dos. Every write goes through `PageRepository`, so the usual rules (ordering,
/// search text, due days) apply, and returns an `AssistantChange` for its card.
///
/// Pages are named by id in what the model sees; the tools also accept a page title, since
/// models sometimes use the title they read.
@MainActor
public struct AssistantTools {
    public let repository: PageRepository
    /// The page the person has open, if any: the default target for new blocks and to-dos.
    public var openPageID: UUID?
    public var now: Date
    public var calendar: Calendar

    public init(repository: PageRepository, openPageID: UUID? = nil, now: Date = .now, calendar: Calendar = .current) {
        self.repository = repository
        self.openPageID = openPageID
        self.now = now
        self.calendar = calendar
    }

    public struct Outcome {
        /// What goes back to the model as the function's result.
        public var response: JSONValue
        public var change: AssistantChange?
    }

    private var today: DueDay { DueDay(now, calendar: calendar) }

    // MARK: - Running

    public func run(_ name: String, _ args: JSONValue) -> Outcome {
        switch name {
        case "search_notes": Outcome(response: searchNotes(args["query"]?.stringValue ?? ""))
        case "read_page": readPage(args["page"]?.stringValue)
        case "list_tasks": Outcome(response: listTasks(args))
        case "create_page": createPage(args)
        case "add_blocks": addBlocks(args)
        case "create_task": createTask(args)
        case "update_task": updateTask(args)
        case "trash_page": trashPage(args)
        case "rename_page": renamePage(args)
        case "move_page": movePage(args)
        default: Outcome(response: ["error": .string("Unknown tool \(name).")])
        }
    }

    /// What the person is asked before a call runs, or `nil` when it can go ahead: reading,
    /// creating and adding to the open page don't ask; changing a to-do, adding to another
    /// page and moving a page to the Trash do. A call that would fail anyway doesn't ask: it
    /// runs and returns its error.
    public func permission(for name: String, _ args: JSONValue, alwaysAllowed: Set<String> = []) -> AssistantPermissionRequest? {
        switch AssistantPermission.effect(ofTool: name) {
        case .read, .ask, .create:
            return nil
        case .add:
            guard let page = findPage(args["page"]?.stringValue) ?? openPage else { return nil }
            let count = min(args["blocks"]?.arrayValue?.count ?? 0, 200)
            guard count > 0,
                  AssistantPermission.needsPermission(tool: name, targetsOpenPage: page.uuid == openPage?.uuid, alwaysAllowed: alwaysAllowed)
            else { return nil }
            return AssistantPermissionRequest(tool: name, action: .addToPage, target: page.title, count: count)
        case .change:
            guard name == "update_task",
                  AssistantPermission.needsPermission(tool: name, targetsOpenPage: false, alwaysAllowed: alwaysAllowed),
                  case .success(let block) = findTask(args["task"]?.stringValue, page: args["page"]?.stringValue),
                  case .success(let changes) = taskChanges(block, args), !changes.isEmpty
            else { return nil }
            return AssistantPermissionRequest(
                tool: name,
                action: .updateTask,
                target: block.plainText,
                place: block.page?.title ?? "",
                changes: changes
            )
        case .remove:
            guard let page = findPage(args["page"]?.stringValue), page.kind != .row else { return nil }
            var subpages = 0
            func count(_ page: Page) {
                for child in page.visibleChildren {
                    subpages += 1
                    count(child)
                }
            }
            count(page)
            return AssistantPermissionRequest(tool: name, action: .trashPage, target: page.title, count: subpages)
        }
    }

    /// Removes what a change created. Returns the ids of pages that went away, so the app can
    /// leave them if they are open.
    @discardableResult
    public func undo(_ change: AssistantChange) -> Set<UUID> {
        switch change.kind {
        case .updatedTask:
            if let id = change.blockID, let block = block(with: id), let previous = change.previous {
                restore(block, to: previous)
            }
            return []
        case .trashedPage:
            if let page = repository.page(with: change.pageID), page.isTrashed {
                repository.restore(page)
            }
            return []
        case .renamedPage:
            if let page = repository.page(with: change.pageID), let title = change.previousTitle {
                repository.rename(page, to: title)
            }
            return []
        case .movedPage:
            if let page = repository.page(with: change.pageID) {
                let parent = change.previousParentID.flatMap { repository.page(with: $0) }
                try? repository.move(page, to: parent)
                if let key = change.previousSortKey { page.sortKey = key }
            }
            return []
        case .createdPage, .addedBlocks, .addedTask:
            break
        }
        var removedPages = Set<UUID>()
        for id in change.createdPageIDs {
            if let page = repository.page(with: id) {
                repository.deletePermanently(page)
                removedPages.insert(id)
            }
        }
        for id in change.createdBlockIDs {
            if let block = block(with: id) {
                repository.deleteBlock(block)
            }
        }
        return removedPages
    }

    // MARK: - Context

    /// The background the model gets with every message: today's date, the page tree (most
    /// recently edited first) and the open page.
    public func context(maxPages: Int = 120, maxPageCharacters: Int = 6000) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE yyyy-MM-dd HH:mm"
        var lines = [
            "Now: \(formatter.string(from: now)) (time zone \(calendar.timeZone.identifier)).",
            "",
            "Pages (id | path), most recently edited first:",
        ]
        let pages = documentPages().sorted { $0.updatedAt > $1.updatedAt }
        for page in pages.prefix(maxPages) {
            lines.append("\(page.uuid.uuidString) | \(path(of: page))")
        }
        if pages.count > maxPages {
            lines.append("… and \(pages.count - maxPages) more; use search_notes to find them.")
        }
        if let id = openPageID, let page = repository.page(with: id), !page.isTrashed {
            lines.append("")
            lines.append("The person has this page open (\(page.uuid.uuidString) | \(path(of: page))):")
            lines.append(String(outline(of: page).prefix(maxPageCharacters)))
        } else {
            lines.append("")
            lines.append("No page is open.")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Declarations

    /// The function declarations sent to the model, in the Gemini `functionDeclarations` form:
    /// the note tools, then Jot's questions.
    nonisolated public static let declarations: JSONValue = .array((noteDeclarations.arrayValue ?? []) + AssistantQuestion.declarations)

    nonisolated private static let noteDeclarations: JSONValue = [
        [
            "name": "search_notes",
            "description": "Searches the person's pages by title and text. Returns up to 8 pages with id, path and a matching snippet.",
            "parameters": [
                "type": "object",
                "properties": ["query": ["type": "string", "description": "Words to look for."]],
                "required": ["query"],
            ],
        ],
        [
            "name": "read_page",
            "description": "Reads a page: its path, subpages and every block, with to-dos, due dates, reminders and repeats.",
            "parameters": [
                "type": "object",
                "properties": ["page": ["type": "string", "description": "The page id (or exact title)."]],
                "required": ["page"],
            ],
        ],
        [
            "name": "list_tasks",
            "description": "Lists to-dos with a due date between two days (inclusive), plus overdue open ones. Defaults: from today to 7 days ahead.",
            "parameters": [
                "type": "object",
                "properties": [
                    "from": ["type": "string", "description": "First day, yyyy-MM-dd."],
                    "to": ["type": "string", "description": "Last day, yyyy-MM-dd."],
                    "include_done": ["type": "boolean", "description": "Also list checked to-dos."],
                ],
            ],
        ],
        [
            "name": "create_page",
            "description": "Creates a new page with blocks. Use for summaries, study questions, plans or notes the person asks for.",
            "parameters": [
                "type": "object",
                "properties": [
                    "title": ["type": "string"],
                    "parent": ["type": "string", "description": "Optional parent page id; omit for a top-level page."],
                    "blocks": blocksSchema,
                ],
                "required": ["title", "blocks"],
            ],
        ],
        [
            "name": "add_blocks",
            "description": "Adds blocks at the end of a page. Defaults to the open page.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": ["type": "string", "description": "Page id; omit for the open page."],
                    "blocks": blocksSchema,
                ],
                "required": ["blocks"],
            ],
        ],
        [
            "name": "create_task",
            "description": "Adds one to-do, optionally with a due day, a reminder time and a repeat. Without a page it goes to the open page, or to the person's weekly page.",
            "parameters": [
                "type": "object",
                "properties": [
                    "text": ["type": "string"],
                    "page": ["type": "string", "description": "Optional page id."],
                    "due": ["type": "string", "description": "Due day, yyyy-MM-dd."],
                    "reminder": ["type": "string", "description": "Reminder time on the due day, HH:mm (24-hour)."],
                    "repeat": ["type": "string", "description": "daily, weekdays, weekly or monthly (weekly and monthly keep the due day's weekday or day of the month)."],
                ],
                "required": ["text"],
            ],
        ],
        [
            "name": "update_task",
            "description": "Changes an existing to-do: checks it off or reopens it, renames it, or moves its due day or reminder. The app asks the person first. Checking off a repeating to-do moves it to its next day.",
            "parameters": [
                "type": "object",
                "properties": [
                    "task": ["type": "string", "description": "The to-do's id from list_tasks, or its exact text."],
                    "page": ["type": "string", "description": "Optional page id, to tell apart to-dos with the same text."],
                    "done": ["type": "boolean"],
                    "text": ["type": "string", "description": "New text."],
                    "due": ["type": "string", "description": "New due day, yyyy-MM-dd; an empty string removes it."],
                    "reminder": ["type": "string", "description": "New reminder time, HH:mm; an empty string removes it."],
                ],
                "required": ["task"],
            ],
        ],
        [
            "name": "trash_page",
            "description": "Moves a page and its subpages to the Trash, where they can be restored for 30 days. Only when the person asks to delete or remove a page. The app asks the person first.",
            "parameters": [
                "type": "object",
                "properties": ["page": ["type": "string", "description": "The page id."]],
                "required": ["page"],
            ],
        ],
        [
            "name": "rename_page",
            "description": "Gives a page a new title. The person can undo it from its card.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": ["type": "string", "description": "The page id."],
                    "title": ["type": "string", "description": "The new title."],
                ],
                "required": ["page", "title"],
            ],
        ],
        [
            "name": "move_page",
            "description": "Moves a page (with its subpages) inside another page, or to the top level. Use it to organize pages into a subject or folder page. The person can undo it from its card.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": ["type": "string", "description": "The page id."],
                    "parent": ["type": "string", "description": "The id of the page to put it in; omit or leave empty for the top level."],
                ],
                "required": ["page"],
            ],
        ],
    ]

    nonisolated private static let blocksSchema: JSONValue = [
        "type": "array",
        "description": "Blocks in order.",
        "items": [
            "type": "object",
            "properties": [
                "type": [
                    "type": "string",
                    "enum": ["paragraph", "heading2", "heading3", "bulleted", "numbered", "todo", "toggle", "quote", "callout", "table"],
                ],
                "text": ["type": "string", "description": "One block's words, without a leading \"- \" or \"## \" (the type says that). **bold**, *italic* and ==highlight== become formatting. For table: the whole table in Markdown, one `| a | b |` line per row, the first row the header, then a `|---|---|` line."],
                "answer": ["type": "string", "description": "For toggle: the text hidden inside (for example the answer to a study question)."],
                "due": ["type": "string", "description": "For todo: due day, yyyy-MM-dd."],
            ],
            "required": ["type", "text"],
        ],
    ]

    // MARK: - Reading tools

    func searchNotes(_ query: String) -> JSONValue {
        let terms = Self.fold(query).split(separator: " ").map(String.init).filter { !$0.isEmpty }
        let pages = documentPages()
        let scored: [(page: Page, score: Int)] = pages.compactMap { page in
            guard !terms.isEmpty else { return (page, 0) }
            let title = Self.fold(page.title)
            let body = Self.fold(page.plainTextCache)
            var score = 0
            for term in terms {
                if title.contains(term) { score += 3 } else if body.contains(term) { score += 1 } else { return nil }
            }
            return (page, score)
        }
        let best = scored
            .sorted { ($0.score, $0.page.updatedAt) > ($1.score, $1.page.updatedAt) }
            .prefix(8)
        let results: [JSONValue] = best.map { entry in
            [
                "id": .string(entry.page.uuid.uuidString),
                "path": .string(path(of: entry.page)),
                "snippet": .string(snippet(of: entry.page, terms: terms)),
            ]
        }
        return ["results": .array(results)]
    }

    func readPage(_ reference: String?) -> Outcome {
        guard let page = findPage(reference) else {
            return Outcome(response: ["error": "No page matches that id or title."])
        }
        let subpages: [JSONValue] = page.visibleChildren.map { child in
            ["id": .string(child.uuid.uuidString), "title": .string(child.title)]
        }
        return Outcome(response: [
            "id": .string(page.uuid.uuidString),
            "path": .string(path(of: page)),
            "subpages": .array(subpages),
            "content": .string(String(outline(of: page).prefix(12000))),
        ])
    }

    func listTasks(_ args: JSONValue) -> JSONValue {
        let from = args["from"]?.stringValue.flatMap(DueDay.init(string:)) ?? today
        let to = args["to"]?.stringValue.flatMap(DueDay.init(string:)) ?? today.adding(days: 7, calendar: calendar)
        let includeDone = args["include_done"]?.boolValue ?? false
        let todo = BlockType.todo.rawValue
        let blocks = (try? repository.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == todo }))) ?? []
        let matching = blocks.filter { block in
            guard let page = block.page, !page.isTrashed, let due = block.dueDay else { return false }
            if block.isChecked && !includeDone { return false }
            let isOverdue = !block.isChecked && due < today
            return (from <= due && due <= to) || isOverdue
        }
        let sorted = matching.sorted {
            ($0.dueDay!, $0.reminderTime ?? ReminderTime(hour: 23, minute: 59), $0.plainText)
                < ($1.dueDay!, $1.reminderTime ?? ReminderTime(hour: 23, minute: 59), $1.plainText)
        }
        let tasks: [JSONValue] = sorted.prefix(60).map { block in
            var entry: [String: JSONValue] = [
                "id": .string(block.uuid.uuidString),
                "text": .string(block.plainText),
                "due": .string(block.dueDay!.string),
                "done": .bool(block.isChecked),
                "page_id": .string(block.page!.uuid.uuidString),
                "page": .string(block.page!.title),
            ]
            if let time = block.reminderTime { entry["reminder"] = .string(time.string) }
            if let rule = block.repeatRule { entry["repeat"] = .string(rule.string) }
            return .object(entry)
        }
        return ["today": .string(today.string), "tasks": .array(tasks)]
    }

    // MARK: - Writing tools

    func createPage(_ args: JSONValue) -> Outcome {
        let title = (args["title"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return Outcome(response: ["error": "A title is needed."]) }
        var parent: Page?
        if let reference = args["parent"]?.stringValue, !reference.isEmpty {
            guard let found = findPage(reference) else {
                return Outcome(response: ["error": "No parent page matches that id or title."])
            }
            parent = found
        }
        let page = repository.createPage(title: title, icon: "file-text", parent: parent)
        let blocks = write(args["blocks"]?.arrayValue ?? [], to: page)
        let change = AssistantChange(
            kind: .createdPage,
            pageID: page.uuid,
            pageTitle: title,
            detail: String(blocks.count),
            createdPageIDs: [page.uuid]
        )
        return Outcome(response: ["created_page_id": .string(page.uuid.uuidString), "blocks": .number(Double(blocks.count))], change: change)
    }

    func addBlocks(_ args: JSONValue) -> Outcome {
        guard let page = findPage(args["page"]?.stringValue) ?? openPage else {
            return Outcome(response: ["error": "No page is open; pass a page id."])
        }
        let specs = args["blocks"]?.arrayValue ?? []
        guard !specs.isEmpty else { return Outcome(response: ["error": "No blocks to add."]) }
        let blocks = write(specs, to: page)
        let change = AssistantChange(
            kind: .addedBlocks,
            pageID: page.uuid,
            pageTitle: page.title,
            detail: String(blocks.count),
            createdBlockIDs: blocks.map(\.uuid)
        )
        return Outcome(response: ["page_id": .string(page.uuid.uuidString), "added": .number(Double(blocks.count))], change: change)
    }

    func createTask(_ args: JSONValue) -> Outcome {
        let text = (args["text"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return Outcome(response: ["error": "The to-do needs text."]) }
        let dueText = args["due"]?.stringValue ?? ""
        let due = DueDay(string: dueText)
        if !dueText.isEmpty && due == nil {
            return Outcome(response: ["error": "Due must be yyyy-MM-dd."])
        }
        let reminderText = args["reminder"]?.stringValue ?? ""
        let reminder = ReminderTime(string: reminderText)
        if !reminderText.isEmpty && reminder == nil {
            return Outcome(response: ["error": "Reminder must be HH:mm."])
        }
        let repeatText = args["repeat"]?.stringValue ?? ""
        let rule = Self.repeatRule(repeatText)
        if !repeatText.isEmpty && rule == nil {
            return Outcome(response: ["error": "Repeat must be daily, weekdays, weekly or monthly."])
        }

        var createdPages: [UUID] = []
        let page: Page
        if let reference = args["page"]?.stringValue, !reference.isEmpty {
            guard let found = findPage(reference) else {
                return Outcome(response: ["error": "No page matches that id or title."])
            }
            page = found
        } else if let open = openPage {
            page = open
        } else if let week = repository.page(with: SampleContent.IDs.week), !week.isTrashed {
            page = week
        } else if let tasks = documentPages().first(where: { $0.parent == nil && $0.title == Self.tasksPageTitle }) {
            page = tasks
        } else {
            page = repository.createPage(title: Self.tasksPageTitle, icon: "list-todo")
            createdPages.append(page.uuid)
        }

        let block = repository.appendBlock(to: page, type: .todo, text: text)
        if let due { repository.setDue(block, due) }
        if let reminder { repository.setReminder(block, reminder, now: now, calendar: calendar) }
        if let rule {
            // "weekly" or "monthly" with no day starts today, keeping today's weekday or date.
            if block.dueDay == nil, ["weekly", "monthly"].contains(repeatText.lowercased()) {
                repository.setDue(block, today)
            }
            repository.setRepeat(block, rule, today: today, calendar: calendar)
        }

        let change = AssistantChange(
            kind: .addedTask,
            pageID: page.uuid,
            pageTitle: page.title,
            detail: text,
            due: block.dueDay,
            reminder: block.reminderTime,
            createdPageIDs: createdPages,
            createdBlockIDs: createdPages.isEmpty ? [block.uuid] : []
        )
        var response: [String: JSONValue] = ["page_id": .string(page.uuid.uuidString), "page": .string(page.title)]
        if let day = block.dueDay { response["due"] = .string(day.string) }
        if let time = block.reminderTime { response["reminder"] = .string(time.string) }
        if let rule = block.repeatRule { response["repeat"] = .string(rule.string) }
        return Outcome(response: .object(response), change: change)
    }

    func updateTask(_ args: JSONValue) -> Outcome {
        let block: Block
        switch findTask(args["task"]?.stringValue, page: args["page"]?.stringValue) {
        case .success(let found): block = found
        case .failure(let failure): return Outcome(response: failure.response)
        }
        let changes: [String: String]
        switch taskChanges(block, args) {
        case .success(let found): changes = found
        case .failure(let failure): return Outcome(response: failure.response)
        }
        guard !changes.isEmpty else {
            return Outcome(response: ["error": "Nothing to change: give done, text, due or reminder with a new value."])
        }
        let previous = snapshot(of: block)
        if let text = changes["text"] { repository.setText(block, text) }
        if let due = changes["due"] { repository.setDue(block, DueDay(string: due)) }
        if let reminder = changes["reminder"] {
            repository.setReminder(block, ReminderTime(string: reminder), now: now, calendar: calendar)
        }
        if let done = changes["done"], (done == "true") != block.isChecked {
            repository.toggleDone(block, today: today, calendar: calendar)
        }
        let page = block.page
        let change = AssistantChange(
            kind: .updatedTask,
            pageID: page?.uuid ?? UUID(),
            pageTitle: page?.title ?? "",
            detail: block.plainText,
            due: block.dueDay,
            reminder: block.reminderTime,
            blockID: block.uuid,
            previous: previous
        )
        var response: [String: JSONValue] = [
            "id": .string(block.uuid.uuidString),
            "text": .string(block.plainText),
            "done": .bool(block.isChecked),
        ]
        if let day = block.dueDay { response["due"] = .string(day.string) }
        if let time = block.reminderTime { response["reminder"] = .string(time.string) }
        return Outcome(response: .object(response), change: change)
    }

    func trashPage(_ args: JSONValue) -> Outcome {
        guard let page = findPage(args["page"]?.stringValue) else {
            return Outcome(response: ["error": "No page matches that id or title."])
        }
        guard page.kind != .row else {
            return Outcome(response: ["error": "That is a database row; it can't be trashed from here."])
        }
        repository.trash(page)
        let change = AssistantChange(kind: .trashedPage, pageID: page.uuid, pageTitle: page.title)
        return Outcome(response: ["trashed_page_id": .string(page.uuid.uuidString), "restorable_days": 30], change: change)
    }

    func renamePage(_ args: JSONValue) -> Outcome {
        guard let page = findPage(args["page"]?.stringValue) else {
            return Outcome(response: ["error": "No page matches that id or title."])
        }
        let title = (args["title"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return Outcome(response: ["error": "A new title is needed."])
        }
        let old = page.title
        guard old != title else {
            return Outcome(response: ["page_id": .string(page.uuid.uuidString), "title": .string(title), "note": "It already had that title."])
        }
        repository.rename(page, to: String(title.prefix(200)))
        let change = AssistantChange(kind: .renamedPage, pageID: page.uuid, pageTitle: page.title, detail: old, previousTitle: old)
        return Outcome(response: ["page_id": .string(page.uuid.uuidString), "title": .string(page.title)], change: change)
    }

    func movePage(_ args: JSONValue) -> Outcome {
        guard let page = findPage(args["page"]?.stringValue) else {
            return Outcome(response: ["error": "No page matches that id or title."])
        }
        guard page.kind != .row else {
            return Outcome(response: ["error": "That is a database row; it stays in its database."])
        }
        var parent: Page?
        let reference = (args["parent"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !reference.isEmpty {
            guard let found = findPage(reference) else {
                return Outcome(response: ["error": "No page matches that parent id or title."])
            }
            guard found.kind == .document else {
                return Outcome(response: ["error": "Pages can only go inside a regular page, not a database or its rows."])
            }
            parent = found
        }
        guard page.parent?.uuid != parent?.uuid else {
            return Outcome(response: ["page_id": .string(page.uuid.uuidString), "path": .string(path(of: page)), "note": "It was already there."])
        }
        let oldParent = page.parent?.uuid
        let oldKey = page.sortKey
        do {
            try repository.move(page, to: parent)
        } catch {
            return Outcome(response: ["error": "A page can't go inside itself or one of its subpages."])
        }
        let change = AssistantChange(
            kind: .movedPage,
            pageID: page.uuid,
            pageTitle: page.title,
            detail: parent?.title ?? "",
            previousParentID: oldParent,
            previousSortKey: oldKey
        )
        return Outcome(response: ["page_id": .string(page.uuid.uuidString), "path": .string(path(of: page))], change: change)
    }

    /// Saves quiz questions as review cards: a new page of toggles, each question with its
    /// answer folded inside, under the page the quiz came from (or at the top level). The
    /// person asks for it from the quiz's results; it has a card with Open and Undo like
    /// anything Jot creates.
    public func saveReviewCards(_ questions: [StudyQuiz.Question], title: String, intro: String) -> AssistantChange? {
        guard !questions.isEmpty else { return nil }
        let parent = questions.lazy.compactMap(\.sourcePageID).compactMap { repository.page(with: $0) }.first { !$0.isTrashed && $0.kind != .row }
        var blocks: [JSONValue] = [["type": "paragraph", "text": .string(intro)]]
        for question in questions {
            var answer = question.kind == .trueFalse
                ? (question.answer == "true" ? Self.trueWord : Self.falseWord)
                : question.answer
            if !question.explanation.isEmpty { answer += "\n" + question.explanation }
            blocks.append(["type": "toggle", "text": .string(question.prompt), "answer": .string(answer)])
        }
        var args: [String: JSONValue] = ["title": .string(title), "blocks": .array(blocks)]
        if let parent { args["parent"] = .string(parent.uuid.uuidString) }
        return createPage(.object(args)).change
    }

    /// How a true-or-false answer reads on a review card. Spanish, like the sample pages.
    static let trueWord = "Verdadero."
    static let falseWord = "Falso."

    /// The page new to-dos go to when nothing else fits.
    static let tasksPageTitle = "Tareas"

    // MARK: - To-dos

    struct ToolFailure: Error {
        var response: JSONValue
        init(_ message: String, candidates: [JSONValue] = []) {
            var object: [String: JSONValue] = ["error": .string(message)]
            if !candidates.isEmpty { object["candidates"] = .array(candidates) }
            response = .object(object)
        }
    }

    /// A to-do by id, else by its text: the exact text first, then text that contains the
    /// words, preferring the given page and then the open one. Several equally good matches
    /// are an error that lists them, so the model can pick one by id.
    func findTask(_ reference: String?, page pageReference: String?) -> Result<Block, ToolFailure> {
        let reference = (reference ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reference.isEmpty else { return .failure(ToolFailure("Say which to-do: its id or text.")) }
        if let id = UUID(uuidString: reference) {
            guard let block = block(with: id), block.type == .todo, let page = block.page, !page.isTrashed else {
                return .failure(ToolFailure("No to-do has that id."))
            }
            return .success(block)
        }
        var scope: Page?
        if let pageReference, !pageReference.isEmpty {
            guard let found = findPage(pageReference) else { return .failure(ToolFailure("No page matches that id or title.")) }
            scope = found
        }
        let todo = BlockType.todo.rawValue
        let blocks = ((try? repository.context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == todo }))) ?? [])
            .filter { block in
                guard let page = block.page, !page.isTrashed else { return false }
                return scope.map { page.uuid == $0.uuid } ?? true
            }
        let folded = Self.fold(reference)
        var matches = blocks.filter { Self.fold($0.plainText) == folded }
        if matches.isEmpty {
            let terms = folded.split(separator: " ").map(String.init)
            matches = blocks.filter { block in
                let text = Self.fold(block.plainText)
                return terms.allSatisfy { text.contains($0) }
            }
        }
        if matches.count > 1, let open = openPage {
            let onOpen = matches.filter { $0.page?.uuid == open.uuid }
            if !onOpen.isEmpty { matches = onOpen }
        }
        if matches.count > 1 {
            // The same text checked and unchecked: the open one is meant.
            let open = matches.filter { !$0.isChecked }
            if open.count == 1 { matches = open }
        }
        switch matches.count {
        case 0:
            return .failure(ToolFailure("No to-do matches that text. Use list_tasks or read_page to find it."))
        case 1:
            return .success(matches[0])
        default:
            let candidates: [JSONValue] = matches.prefix(8).map { block in
                [
                    "id": .string(block.uuid.uuidString),
                    "text": .string(block.plainText),
                    "page": .string(block.page?.title ?? ""),
                    "done": .bool(block.isChecked),
                ]
            }
            return .failure(ToolFailure("Several to-dos match; call again with one of these ids.", candidates: candidates))
        }
    }

    /// What `update_task` would change, by name, with only the values that differ from now.
    func taskChanges(_ block: Block, _ args: JSONValue) -> Result<[String: String], ToolFailure> {
        var changes: [String: String] = [:]
        if let done = args["done"]?.boolValue, done != block.isChecked {
            changes["done"] = done ? "true" : "false"
        }
        if let text = args["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, text != block.plainText {
            changes["text"] = text
        }
        if let dueText = args["due"]?.stringValue?.trimmingCharacters(in: .whitespaces) {
            if !dueText.isEmpty, DueDay(string: dueText) == nil { return .failure(ToolFailure("Due must be yyyy-MM-dd, or empty to remove it.")) }
            if dueText != (block.dueDay?.string ?? "") { changes["due"] = dueText }
        }
        if let reminderText = args["reminder"]?.stringValue?.trimmingCharacters(in: .whitespaces) {
            let time = ReminderTime(string: reminderText)
            if !reminderText.isEmpty, time == nil { return .failure(ToolFailure("Reminder must be HH:mm, or empty to remove it.")) }
            if (time?.string ?? "") != (block.reminderTime?.string ?? "") { changes["reminder"] = time?.string ?? "" }
        }
        return .success(changes)
    }

    private func snapshot(of block: Block) -> TaskSnapshot {
        TaskSnapshot(
            text: block.plainText,
            isChecked: block.isChecked,
            due: block.dueDay?.string,
            reminder: block.reminderTime?.string,
            repeatRule: block.repeatRule?.string
        )
    }

    /// Puts a to-do back the way it was before Jot changed it.
    private func restore(_ block: Block, to previous: TaskSnapshot) {
        if block.plainText != previous.text { repository.setText(block, previous.text) }
        if block.isChecked != previous.isChecked { repository.setChecked(block, previous.isChecked) }
        // Straight onto the block: the setters would fill in a day for a reminder or a repeat.
        block.dueDay = previous.due.flatMap(DueDay.init(string:))
        block.reminderTime = previous.reminder.flatMap(ReminderTime.init(string:))
        block.repeatRule = previous.repeatRule.flatMap(RepeatRule.init(string:))
        block.updatedAt = .now
        if let page = block.page { repository.refreshPlainText(of: page) }
    }

    // MARK: - Helpers

    private var openPage: Page? {
        guard let id = openPageID, let page = repository.page(with: id), !page.isTrashed, page.kind != .database else { return nil }
        return page
    }

    private func documentPages() -> [Page] {
        repository.livePages().filter { $0.kind != .row && !$0.isTrashed }
    }

    private func block(with uuid: UUID) -> Block? {
        var descriptor = FetchDescriptor<Block>(predicate: #Predicate { $0.uuid == uuid })
        descriptor.fetchLimit = 1
        return try? repository.context.fetch(descriptor).first
    }

    /// A page by id, else by exact title (ignoring case and accents).
    public func findPage(_ reference: String?) -> Page? {
        guard let reference = reference?.trimmingCharacters(in: .whitespacesAndNewlines), !reference.isEmpty else { return nil }
        if let id = UUID(uuidString: reference) {
            if let page = repository.page(with: id), !page.isTrashed { return page }
            return nil
        }
        let folded = Self.fold(reference)
        return documentPages()
            .filter { Self.fold($0.title) == folded }
            .max { $0.updatedAt < $1.updatedAt }
    }

    private func path(of page: Page) -> String {
        (page.ancestors + [page]).map { $0.title.isEmpty ? "Untitled" : $0.title }.joined(separator: " › ")
    }

    /// The page's blocks as plain lines, the way a person would write them in a text file.
    private func outline(of page: Page) -> String {
        if page.kind == .database, let database = page.database {
            let rows = repository.outline(of: database)
            return rows.isEmpty ? "[database with no rows]" : rows
        }
        return page.orderedBlocks.compactMap { block -> String? in
            let indent = String(repeating: "  ", count: block.indent)
            let text = block.plainText
            switch block.type {
            case .heading1: return "\(indent)# \(text)"
            case .heading2: return "\(indent)## \(text)"
            case .heading3: return "\(indent)### \(text)"
            case .bulleted: return "\(indent)- \(text)"
            case .numbered: return "\(indent)1. \(text)"
            case .todo:
                var line = "\(indent)- [\(block.isChecked ? "x" : " ")] \(text)"
                var extras: [String] = []
                if let due = block.dueDay { extras.append("due \(due.string)") }
                if let time = block.reminderTime { extras.append("reminder \(time.string)") }
                if let rule = block.repeatRule { extras.append("repeats \(rule.string)") }
                if !extras.isEmpty { line += " (\(extras.joined(separator: ", ")))" }
                return line
            case .toggle: return "\(indent)▸ \(text)"
            case .quote: return "\(indent)> \(text)"
            case .callout: return "\(indent)[note] \(text)"
            case .code: return "\(indent)```\n\(text)\n```"
            case .divider: return "\(indent)---"
            case .canvas: return "\(indent)[handwriting canvas]"
            case .image: return "\(indent)[image]"
            case .pdf: return "\(indent)[PDF]"
            case .equation: return "\(indent)$$ \(text) $$"
            case .bookmark:
                let bookmark = block.bookmark
                return "\(indent)[link: \(bookmark?.title ?? bookmark?.host ?? "") — \(bookmark?.url ?? "")]"
            case .file: return "\(indent)[file: \(block.asset?.filename ?? "")]"
            case .audio: return "\(indent)[voice recording: \(block.asset?.filename ?? "")]"
            case .tableOfContents: return "\(indent)[table of contents]"
            case .columns, .columnBreak: return nil
            case .pageLink:
                let title = block.linkedPageID.flatMap { repository.page(with: $0) }?.title ?? "missing page"
                return "\(indent)[link to page: \(title)]"
            case .databaseEmbed:
                guard let target = block.linkedPageID.flatMap({ repository.page(with: $0) }), let database = target.database else {
                    return "\(indent)[database]"
                }
                let rows = repository.outline(of: database)
                return "\(indent)[database: \(target.title)]" + (rows.isEmpty ? " (no rows)" : "\n" + rows)
            case .table: return block.table.markdown
            case .paragraph: return text.isEmpty ? nil : "\(indent)\(text)"
            }
        }
        .joined(separator: "\n")
    }

    private func snippet(of page: Page, terms: [String]) -> String {
        let lines = page.plainTextCache.split(separator: "\n").map(String.init)
        let line = lines.first { line in terms.contains { Self.fold(line).contains($0) } } ?? lines.first ?? ""
        return String(line.prefix(160))
    }

    /// Writes block specs from the model at the end of a page. Unknown types become paragraphs.
    /// Models often write Markdown ("## Title", "- **word**: …", or a whole page in one block):
    /// it becomes real blocks and formatting rather than symbols left in the text.
    private func write(_ specs: [JSONValue], to page: Page) -> [Block] {
        var created: [Block] = []
        let allowed: Set<BlockType> = [.paragraph, .heading2, .heading3, .bulleted, .numbered, .todo, .toggle, .quote, .callout, .code]
        for spec in specs.prefix(200) {
            let text = spec["text"]?.stringValue ?? ""
            let typeName = spec["type"]?.stringValue ?? "paragraph"
            // A table, asked for by name or written as Markdown in any block.
            if typeName == "table" || text.hasPrefix("|"), let table = TableContent(markdown: text) {
                created.append(repository.insertTable(in: page, after: page.orderedBlocks.last, content: table))
                continue
            }
            let type = BlockType(rawValue: typeName).flatMap { allowed.contains($0) && $0 != .code ? $0 : nil } ?? .paragraph
            let lines = MarkdownBlocks.lines(text, as: type)
            let parts = lines.isEmpty ? [MarkdownBlocks.Line(type: type, text: "")] : lines
            var specBlock: Block?
            for line in parts.prefix(200) {
                if line.type == .table, let table = TableContent(markdown: line.text) {
                    created.append(repository.insertTable(in: page, after: page.orderedBlocks.last, content: table))
                    continue
                }
                let lineType = allowed.contains(line.type) ? line.type : .paragraph
                let block = repository.appendBlock(to: page, type: lineType, text: line.text, indent: line.indent, isChecked: line.isChecked)
                if !line.rich.isEmpty { repository.setText(block, line.text, rich: line.rich) }
                created.append(block)
                // The spec's own extras (a due day, a toggle's answer) go to its first block of
                // its own type.
                if specBlock == nil, lineType == type { specBlock = block }
            }
            if type == .todo, let block = specBlock, let due = spec["due"]?.stringValue.flatMap(DueDay.init(string:)) {
                repository.setDue(block, due)
            }
            if type == .toggle, let block = specBlock, let answer = spec["answer"]?.stringValue, !answer.isEmpty {
                for line in MarkdownBlocks.lines(answer).prefix(50) where line.type != .table {
                    let lineType = allowed.contains(line.type) && line.type != .toggle ? line.type : .paragraph
                    let child = repository.appendBlock(to: page, type: lineType, text: line.text, indent: 1 + line.indent, isChecked: line.isChecked)
                    if !line.rich.isEmpty { repository.setText(child, line.text, rich: line.rich) }
                    created.append(child)
                }
                repository.setCollapsed(block, true)
            }
        }
        return created
    }

    /// Accepts the stored forms (`weekly-2`) and the plain words the model is told to use.
    static func repeatRule(_ text: String) -> RepeatRule? {
        switch text.lowercased() {
        case "weekly": .weekly(weekday: 1)
        case "monthly": .monthly(day: 1)
        default: RepeatRule(string: text.lowercased())
        }
    }

    /// Lowercased without accents, for matching "Krebs" with "krebs" and "examen" with "exámen".
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }
}
