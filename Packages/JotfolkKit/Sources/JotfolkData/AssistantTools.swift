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
        /// Blocks of a page changed, removed, inserted or moved (see `edit`).
        case editedPage
        /// Rows and properties added to or changed in a database.
        case editedDatabase
        /// Pages put in order: a folder made, a look, a place, a favorite, a copy, one back from
        /// the Trash, or a database's view. `memory` says which.
        case arrangedPages
        /// Several to-dos given another day at once.
        case plannedTasks
        /// Cells written or charts added in a spreadsheet.
        case editedSheet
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
    /// For `editedPage`: what changed, to show it and put it back.
    public var edit: PageEdit?
    /// For `editedDatabase`: the rows and properties added, and the rows as they were.
    public var database: DatabaseEdit?
    /// For `arrangedPages`, `plannedTasks` and `editedSheet`: what was done and how it was before.
    public var memory: ChangeMemory?
    /// For `trashedPage`: the ones that went with it in the same go.
    public var otherPageIDs: [UUID] = []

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
        previousSortKey: String? = nil,
        edit: PageEdit? = nil,
        database: DatabaseEdit? = nil,
        memory: ChangeMemory? = nil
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
        self.database = database
        self.previous = previous
        self.previousTitle = previousTitle
        self.previousParentID = previousParentID
        self.previousSortKey = previousSortKey
        self.edit = edit
        self.memory = memory
    }
}

/// A to-do as it was before Jot changed it, stored in the forms the block keeps.
public struct TaskSnapshot: Codable, Hashable, Sendable {
    public var text: String
    public var isChecked: Bool
    public var due: String?
    public var reminder: String?
    public var repeatRule: String?
    public var minutes: Int?
    /// Missing in what was kept before Jot could change alarms and lengths.
    public var isAlarm: Bool?
    /// Empty for none; missing in what was kept before there were priorities.
    public var priority: String?

    public init(text: String, isChecked: Bool, due: String? = nil, reminder: String? = nil, repeatRule: String? = nil, minutes: Int? = nil, isAlarm: Bool? = nil, priority: String? = nil) {
        self.text = text
        self.isChecked = isChecked
        self.due = due
        self.reminder = reminder
        self.repeatRule = repeatRule
        self.minutes = minutes
        self.isAlarm = isAlarm
        self.priority = priority
    }
}

/// How things were before Jot arranged pages, planned to-dos or wrote in a spreadsheet. It keeps
/// only what that one call changed, so undoing it leaves alone whatever was done since.
public struct ChangeMemory: Codable, Hashable, Sendable {
    /// What was done, for the card's words.
    public enum Action: String, Codable, Sendable {
        case folder, look, favorite, unfavorite, order, duplicate, restore
        case view, newView
        case spread
        case sheet
        /// Pages joined into one, one made into several, words changed wherever they were, and a page
        /// put back as an earlier version has it.
        case merged, split, replaced, version
    }

    public struct Place: Codable, Hashable, Sendable {
        /// `nil` is the top level.
        public var parent: UUID?
        public var sortKey: String
    }

    public struct Look: Codable, Hashable, Sendable {
        public var icon: String?
    }

    /// When a page went to the Trash, and when it had last been edited.
    public struct Trash: Codable, Hashable, Sendable {
        public var since: Date
        public var editedAt: Date
    }

    /// A page as it was, in only what changed.
    public struct PageBefore: Codable, Hashable, Sendable {
        public var id: UUID
        public var title: String?
        public var place: Place?
        public var look: Look?
        public var isFavorite: Bool?
        public var trash: Trash?
        /// It was given a cover.
        public var gotCover: Bool?
        /// The one it had: one of the app's own by its name, or a picture kept on this device by its id.
        public var oldCover: String?
    }

    /// What a page said, in only what changed.
    public struct EditBefore: Codable, Hashable, Sendable {
        public var id: UUID
        public var edit: PageEdit
    }

    public struct TaskBefore: Codable, Hashable, Sendable {
        public var id: UUID
        public var due: String?
    }

    public struct ViewBefore: Codable, Hashable, Sendable {
        public var id: UUID
        /// Both missing for a view that is new.
        public var type: String?
        public var config: Data?
    }

    /// The cells of a sheet as they were (blank where there was nothing), and its size.
    public struct TabBefore: Codable, Hashable, Sendable {
        public var id: String
        public var cells: [String: SheetCell]
        public var rows: Int
        public var columns: Int
    }

    public struct SheetBefore: Codable, Hashable, Sendable {
        public var block: UUID
        public var tabs: [TabBefore] = []
        /// The charts it added.
        public var charts: [String] = []

        public var cellCount: Int { tabs.reduce(0) { $0 + $1.cells.count } }
    }

    public var action: Action
    public var pages: [PageBefore] = []
    /// Pages beside those, whose place in the line had to be written again to make room.
    public var siblings: [PageBefore] = []
    public var tasks: [TaskBefore] = []
    /// The pages whose words changed, and those that went to the Trash.
    public var edits: [EditBefore]?
    public var trashed: [UUID]?
    public var view: ViewBefore?
    public var sheet: SheetBefore?

    public init(action: Action) { self.action = action }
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
    /// The pages this answer is editing, as they were before: one card per page.
    public var edits: EditSession
    /// What a new database's own status and date are called, in the person's language.
    public var databaseNames: DatabaseNames
    /// The job's project page, from its plan: writes outside it are refused, and new pages
    /// go into it by default.
    public var project: UUID?
    /// Pages the assistant itself created in this conversation: changing them doesn't ask.
    public var ownPages: Set<UUID> = []
    /// To-dos the assistant itself wrote in this conversation, wherever they are: the same.
    public var ownTasks: Set<UUID> = []
    /// What the person asked for, in their words: a to-do they name there isn't asked about again.
    public var request = ""
    /// They've asked for something to go: what they throw away isn't asked about again.
    public var wantsGone = false
    /// Pages made in the work under way: it can take back what it has just made.
    public var newPages: Set<UUID> = []
    /// Whether others see a page: what happens there is theirs too.
    public var isShared: (Page) -> Bool = { _ in false }
    /// The person asked from inside the project, a code one: the work is in its files, and nothing
    /// else is made for it.
    public var isInRoom = false
    /// What would make something of its own beside the project's files.
    static let makesApart: Set<String> = ["create_page", "make_folder", "make_smart_folder", "create_database", "make_spreadsheet", documentTool, deckTool, boardTool, "duplicate_page", "save_link"]
    /// Whether a page may be written in: someone else's, shared only to look at, may not.
    public var canEdit: (Page) -> Bool = { _ in true }
    /// Whether a page may be moved or deleted: the top of what someone else shared may not.
    public var canMove: (Page) -> Bool = { _ in true }
    /// Whether the app can draw an icon of this name.
    public var knowsIcon: (String) -> Bool = { _ in true }

    public init(
        repository: PageRepository,
        openPageID: UUID? = nil,
        now: Date = .now,
        calendar: Calendar = .current,
        edits: EditSession = EditSession(),
        databaseNames: DatabaseNames = .english,
        project: UUID? = nil
    ) {
        self.repository = repository
        self.openPageID = openPageID
        self.now = now
        self.calendar = calendar
        self.edits = edits
        self.databaseNames = databaseNames
        self.project = project
    }

    public struct Outcome {
        /// What goes back to the model as the function's result.
        public var response: JSONValue
        public var change: AssistantChange?
        /// The blocks whose words are new, in reading order.
        public var written: [UUID] = []
        /// The blocks or rows this one call changed. A card's edit covers the whole answer.
        var touched: [UUID] = []

        public init(response: JSONValue, change: AssistantChange? = nil, written: [UUID] = []) {
            self.response = response
            self.change = change
            self.written = written
        }
    }

    var today: DueDay { DueDay(now, calendar: calendar) }

    /// A day as the model reads it: "2026-12-16 (Wednesday)".
    func dayLine(_ day: DueDay) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE"
        return "\(day.string) (\(formatter.string(from: day.date(calendar: calendar))))"
    }

    /// Why a to-do can't go on a day that has passed, unless the person meant it (past: true).
    /// A model that didn't check the date it was given gets the real one here.
    func pastDayRefusal(_ day: DueDay, args: JSONValue) -> String? {
        guard day < today, args["past"]?.boolValue != true else { return nil }
        return "\(dayLine(day)) has already passed: today is \(dayLine(today)). Use today or a later day. If the person really wants it on a past day, call again with past: true. If the date came from the person, check it with them: it may be a mistake, or the plan around it may no longer make sense."
    }

    /// A note when a reminder set for today is already behind the clock: it won't ring.
    func passedReminderNote(_ block: Block) -> String? {
        guard block.dueDay == today, let time = block.reminderTime else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        guard let hour = parts.hour, let minute = parts.minute,
              time.hour * 60 + time.minute <= hour * 60 + minute else { return nil }
        return "The reminder at \(time.string) today is already past (it's \(String(format: "%02d:%02d", hour, minute)) now), so it won't ring. Move it to a later time or day if it should."
    }

    // MARK: - Running

    public func run(_ name: String, _ args: JSONValue) -> Outcome {
        let args = settled(name, args)
        if let refusal = refusal(name, args) { return Outcome(response: ["error": .string(refusal)]) }
        return switch name {
        case "search_notes": Outcome(response: searchNotes(args["query"]?.stringValue ?? ""))
        case "read_page": readPage(args["page"]?.stringValue, part: args["part"]?.intValue ?? 1, find: args["find"]?.stringValue)
        case "list_tasks": Outcome(response: listTasks(args))
        case "create_page": createPage(args)
        case "save_link": saveLink(args)
        case "add_blocks": addBlocks(args)
        case "create_task": createTask(args)
        case "update_task": updateTask(args)
        case "trash_page": trashPage(args)
        case "rename_page": renamePage(args)
        case "move_page": movePage(args)
        case "edit_block": editBlock(args)
        case "insert_blocks": insertBlocks(args)
        case "delete_blocks": deleteBlocks(args)
        case "move_blocks": moveBlocks(args)
        case "replace_text": replaceText(args)
        case "write_page": writePage(args)
        case "create_database": createDatabase(args)
        case "add_rows": addRowsTool(args)
        case "update_rows": updateRows(args)
        case "add_property": addPropertyTool(args)
        case "project_tree": projectTree(args)
        case "read_file": readFile(args)
        case "write_file": writeFile(args)
        case "make_folder": makeFolder(args)
        case "set_look": setLook(args)
        case Self.placeImageTool: placeImage(args)
        case "set_favorite": setFavorite(args)
        case "place_page": placePage(args)
        case "duplicate_page": duplicatePage(args)
        case "list_trash": listTrash()
        case "restore_page": restorePage(args)
        case "list_library": listLibrary(args)
        case "spread_late": spreadLate()
        case "read_sheet": readSheet(args)
        case "make_spreadsheet": makeSpreadsheet(args)
        case "write_cells": writeCells(args)
        case "add_chart": addChart(args)
        case Self.documentTool: makeDocument(args)
        case Self.paperTool: setPaper(args)
        case Self.deckTool: makePresentation(args)
        case Self.slidesTool: editSlides(args)
        case Self.boardTool: makeBoard(args)
        case Self.mergeTool: mergePages(args)
        case Self.splitTool: splitPage(args)
        case Self.replaceAllTool: replaceEverywhere(args)
        case Self.lookBackTool: lookBack(args)
        case "set_view": setView(args)
        case "delete_rows": deleteRows(args)
        case "rename_property": renamePropertyTool(args)
        default: Outcome(response: ["error": .string("Unknown tool \(name).")])
        }
    }

    /// Why a call isn't done at all, by where it would do it.
    func refusal(_ name: String, _ args: JSONValue) -> String? {
        if isInRoom, let projectPage, Self.makesApart.contains(name), !growsBoard(name, args) {
            return "The person is inside “\(projectPage.title)” and wants it done there, not in something new. Write its files: write_file with a path (add content to the ones it has, or new ones)."
        }
        if let projectPage, let refusal = scopeRefusal(name, args, project: projectPage) { return refusal }
        return rightsRefusal(name, args)
    }

    /// The call with its place filled in: in a job's project, new pages go into the project
    /// unless the call names a place.
    func settled(_ name: String, _ args: JSONValue) -> JSONValue {
        let makesPages: Set<String> = ["create_page", "make_folder", "make_spreadsheet", "create_database", Self.documentTool, Self.deckTool, Self.boardTool]
        guard let projectPage, makesPages.contains(name), !growsBoard(name, args), case .object(var object) = args,
              (args["parent"]?.stringValue ?? "").isEmpty, (args["in_page"]?.stringValue ?? "").isEmpty else { return args }
        object["parent"] = .string(projectPage.uuid.uuidString)
        return .object(object)
    }

    /// It adds to a board there is, instead of making one.
    public func growsBoard(_ name: String, _ args: JSONValue) -> Bool {
        name == Self.boardTool && !(args["page"]?.stringValue ?? "").isEmpty
    }

    /// The page in front of the person, or a file of the project they have open: asked from there,
    /// its files are what they mean.
    private func isOpen(_ page: Page) -> Bool {
        guard let open = openPage else { return false }
        if page.uuid == open.uuid { return true }
        guard page.fileType != nil, repository.projectRoot(of: page) != nil else { return false }
        return page.ancestors.contains { $0.uuid == open.uuid }
    }

    /// The page is one they named in what they asked: “añádelo a Recetas” is already the yes.
    func isNamed(_ page: Page?) -> Bool { page.map { JotRequest.names($0.title, in: request) } ?? false }

    /// They've asked for it to go, or it's something it has just made: it goes to the Trash, where it
    /// waits thirty days, and its card brings it back. What others see is always asked.
    private func mayGo(_ pages: [Page]) -> Bool {
        !pages.contains(where: isShared) && (wantsGone || pages.allSatisfy { newPages.contains($0.uuid) })
    }

    /// The pages a call throws away. The ones inside another of them go with it.
    public func pagesToTrash(_ args: JSONValue) -> [Page] {
        var seen: Set<UUID> = []
        let pages = (pageList(args["pages"]) + pageList(args["page"])).compactMap { findPage($0) }.filter { $0.kind != .row && seen.insert($0.uuid).inserted }
        return pages.filter { page in !page.ancestors.contains { seen.contains($0.uuid) } }
    }

    /// What the person is asked before a call runs, or `nil` when it can go ahead. What they've asked
    /// for is just done, and so is reading, creating, arranging and adding to the open page: it asks
    /// for what would be its own idea, by changing or throwing away what's theirs, and for what others
    /// see. A call that would fail anyway doesn't ask: it runs and returns its error.
    public func permission(for name: String, _ args: JSONValue, alwaysAllowed: Set<String> = []) -> AssistantPermissionRequest? {
        if rightsRefusal(name, args) != nil { return nil }
        if Self.shapingTools.contains(name) { return shapingPermission(name, args, alwaysAllowed: alwaysAllowed) }
        if name == "delete_rows" {
            guard let page = findDatabase(args["database"]?.stringValue), let database = page.database, !mayGo([page]), !alwaysAllowed.contains(name) else { return nil }
            let rows = pageList(args["rows"]).compactMap { findRow($0, in: database) }
            guard !rows.isEmpty else { return nil }
            return AssistantPermissionRequest(tool: name, action: .trashRows, target: page.title, count: rows.count)
        }
        // Changing a database asks, unless it is open, shown in the open page or Jot's own.
        if Self.databaseTools.contains(name), name != "create_database" {
            guard let database = findDatabase(args["database"]?.stringValue), !ownPages.contains(database.uuid), !isNamed(database),
                  AssistantPermission.needsPermission(tool: name, targetsOpenPage: isInFront(database), alwaysAllowed: alwaysAllowed)
            else { return nil }
            return AssistantPermissionRequest(tool: name, action: .editPage, target: database.title)
        }
        // Writing a new file creates; rewriting one the person has asks, like editing a page.
        if name == "write_file" {
            guard let page = existingFile(args), !ownPages.contains(page.uuid),
                  AssistantPermission.needsPermission(tool: name, targetsOpenPage: isOpen(page), alwaysAllowed: alwaysAllowed)
            else { return nil }
            return AssistantPermissionRequest(tool: name, action: .editPage, target: page.title)
        }
        switch AssistantPermission.effect(ofTool: name) {
        case .read, .ask, .create, .arrange:
            return nil
        // A new board is something new, wherever they are.
        case .edit where name == Self.boardTool && !growsBoard(name, args):
            return nil
        case .edit:
            guard let page = findPage(args["page"]?.stringValue) ?? openPage,
                  !ownPages.contains(page.uuid), !isNamed(page), !(name == "delete_blocks" && wantsGone && !isShared(page)),
                  AssistantPermission.needsPermission(tool: name, targetsOpenPage: isOpen(page), alwaysAllowed: alwaysAllowed)
            else { return nil }
            return AssistantPermissionRequest(tool: name, action: .editPage, target: page.title)
        case .add:
            guard let page = findPage(args["page"]?.stringValue) ?? openPage, !ownPages.contains(page.uuid), !isNamed(page) else { return nil }
            let count = min(args["blocks"]?.arrayValue?.count ?? 0, 200)
            guard count > 0,
                  AssistantPermission.needsPermission(tool: name, targetsOpenPage: isOpen(page), alwaysAllowed: alwaysAllowed)
            else { return nil }
            return AssistantPermissionRequest(tool: name, action: .addToPage, target: page.title, count: count)
        case .change:
            guard AssistantPermission.needsPermission(tool: name, targetsOpenPage: false, alwaysAllowed: alwaysAllowed) else { return nil }
            if name == "spread_late" {
                let late = lateTasks().map(\.plainText)
                guard !late.isEmpty, !JotRequest.asksToPlan(request) else { return nil }
                return AssistantPermissionRequest(tool: name, action: .updateTask, target: late.prefix(3).joined(separator: ", "), count: late.count)
            }
            if name == "move_page" || name == "place_page", let page = findPage(args["page"]?.stringValue) {
                let home = name == "move_page" ? findPage(args["parent"]?.stringValue) : (findPage(args["before"]?.stringValue) ?? findPage(args["after"]?.stringValue))?.parent
                // Put where others are, they'd see it.
                let isShown = home.map(isShared) == true && !isShared(page) && !isNamed(home)
                if !isShown, ownPages.contains(page.uuid) || isNamed(page) || JotRequest.asksToArrange(request) { return nil }
            }
            guard name == "update_task" else {
                // A tool this version doesn't know: the person decides, by the page it names or its own name.
                return AssistantPermissionRequest(tool: name, action: .editPage, target: findPage(args["page"]?.stringValue)?.title ?? name)
            }
            guard case .success(let block) = findTask(args["task"]?.stringValue, page: args["page"]?.stringValue),
                  case .success(let changes) = taskChanges(block, args), !changes.isEmpty
            else { return nil }
            if ownTasks.contains(block.uuid) || block.page.map({ ownPages.contains($0.uuid) }) == true
                || JotRequest.names(block.plainText, in: request) || JotRequest.asksToPlan(request) { return nil }
            return AssistantPermissionRequest(
                tool: name,
                action: .updateTask,
                target: block.plainText,
                place: block.page?.title ?? "",
                changes: changes
            )
        case .remove:
            let pages = pagesToTrash(args)
            guard let page = pages.first, !mayGo(pages), !alwaysAllowed.contains(name) else { return nil }
            var subpages = 0
            func count(_ page: Page) {
                for child in page.visibleChildren {
                    subpages += 1
                    count(child)
                }
            }
            pages.forEach(count)
            var asked = AssistantPermissionRequest(tool: name, action: .trashPage, target: page.title, count: subpages)
            if pages.count > 1 { asked.list = pages.map(\.title) }
            return asked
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
            for page in ([change.pageID] + change.otherPageIDs).compactMap({ repository.page(with: $0) }) where page.isTrashed { repository.restore(page) }
            return []
        case .renamedPage:
            if let page = repository.page(with: change.pageID), let title = change.previousTitle {
                repository.rename(page, to: title)
            }
            return []
        case .editedPage:
            if let edit = change.edit, let page = repository.page(with: change.pageID) {
                repository.revert(edit, in: page)
            }
            edits.forget(change.pageID)
            return []
        case .movedPage:
            if let page = repository.page(with: change.pageID) {
                let parent = change.previousParentID.flatMap { repository.page(with: $0) }
                try? repository.move(page, to: parent)
                if let key = change.previousSortKey { page.sortKey = key }
            }
            return []
        case .editedDatabase:
            undoDatabase(change)
            return []
        case .arrangedPages:
            return undoArranging(change)
        case .plannedTasks:
            undoPlanning(change)
            return []
        case .editedSheet:
            undoSheet(change)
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
    public func context(maxPages: Int = 120, maxPageCharacters: Int = 9000) -> String {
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
        var pages = documentPages().sorted { $0.updatedAt > $1.updatedAt }
        if let projectPage {
            // Working in a project: its pages are all that matter, and the list stays short.
            pages = pages.filter { isInProject($0, project: projectPage) }
            lines[2] = "This job's project is “\(projectPage.title)” (\(projectPage.uuid.uuidString)). Every write must land inside it. Its pages (id | path):"
        }
        for page in pages.prefix(maxPages) {
            lines.append("\(page.uuid.uuidString) | \(path(of: page))")
        }
        if pages.count > maxPages {
            lines.append("… and \(pages.count - maxPages) more; use search_notes to find them.")
        }
        if let id = openPageID, let page = repository.page(with: id), !page.isTrashed {
            lines.append("")
            lines.append("The page they have open, or had last (WHERE THE PERSON IS NOW says which) (\(page.uuid.uuidString) | \(path(of: page))):")
            lines.append("Each block starts with its id in brackets, for edit_block, insert_blocks, delete_blocks and move_blocks.")
            lines.append(String(outline(of: page, withRefs: true).prefix(maxPageCharacters)))
            if let project = projectContextLine() { lines.append(project) }
        } else {
            lines.append("")
            lines.append("No page is open.")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Declarations

    /// The function declarations sent to the model, in the Gemini `functionDeclarations` form:
    /// the note tools, then Jot's questions.
    nonisolated public static let declarations: JSONValue = .array(
        (noteDeclarations.arrayValue ?? []) + projectDeclarations + [checkWebDeclaration] + databaseDeclarations + libraryDeclarations + sheetDeclarations + paperDeclarations + boardDeclarations + shapingDeclarations + [JotDocument.declaration, EditReview.declaration, JotPlan.declaration] + AssistantQuestion.declarations
    )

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
            "description": "Reads a page: its path, subpages and every block, with to-dos, due dates, reminders and repeats. A long one comes in parts; what was said in a recorded meeting comes last, with its times.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": ["type": "string", "description": "The page id (or exact title)."],
                    "part": ["type": "integer", "description": "Which part of a long page, from 1."],
                    "find": ["type": "string", "description": "Only what's around these words: for one thing in a long page or a meeting."],
                ],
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
            "description": "Adds one to-do, optionally with a due day, a reminder time, a repeat and a priority. Without a page it goes to “Tareas”, the person's list, which is right for anything loose: an errand, a call, an appointment. Give a page only when it's about that very thing and holds its to-dos, or when they say so. For something every day or every weekday, make one to-do with repeat, not one per day. A day that has passed is refused unless past is true.",
            "parameters": [
                "type": "object",
                "properties": [
                    "text": ["type": "string"],
                    "page": ["type": "string", "description": "Only when a page is about this very thing: its id. Omit it otherwise."],
                    "due": ["type": "string", "description": "Due day, yyyy-MM-dd."],
                    "reminder": ["type": "string", "description": "Reminder time on the due day, HH:mm (24-hour)."],
                    "minutes": ["type": "integer", "description": "How long it takes, 15 to 1440. Needs a reminder time."],
                    "repeat": ["type": "string", "description": "daily, weekdays (Monday to Friday), weekly or monthly (weekly and monthly keep the due day's weekday or day of the month)."],
                    "priority": ["type": "string", "enum": ["high", "medium", "low"], "description": "Only when they give it one. It shows as a flag: never write it in the text."],
                    "past": ["type": "boolean", "description": "Only when the person wants it on a day that has already passed."],
                ],
                "required": ["text"],
            ],
        ],
        [
            "name": "update_task",
            "description": "Changes an existing to-do: checks it off or reopens it, renames it, or changes its due day, reminder, length, repeat, priority or alarm. The app asks the person first. Checking off a repeating to-do moves it to its next day.",
            "parameters": [
                "type": "object",
                "properties": [
                    "task": ["type": "string", "description": "The to-do's id from list_tasks, or its exact text."],
                    "page": ["type": "string", "description": "Optional page id, to tell apart to-dos with the same text."],
                    "done": ["type": "boolean"],
                    "text": ["type": "string", "description": "New text."],
                    "due": ["type": "string", "description": "New due day, yyyy-MM-dd; an empty string removes it."],
                    "reminder": ["type": "string", "description": "New reminder time, HH:mm; an empty string removes it."],
                    "minutes": ["type": "integer", "description": "How long it takes, 15 to 1440; 0 removes it. Needs a reminder time."],
                    "repeat": ["type": "string", "description": "daily, weekdays, weekly or monthly; an empty string stops it."],
                    "alarm": ["type": "boolean", "description": "Ring as an alarm instead of a notification. Needs a reminder time."],
                    "priority": ["type": "string", "enum": ["high", "medium", "low", "none"]],
                    "past": ["type": "boolean", "description": "Only when the person wants it moved to a day that has already passed."],
                ],
                "required": ["task"],
            ],
        ],
        [
            "name": "trash_page",
            "description": "Moves pages, with their subpages, to the Trash, where they can be restored for 30 days. Only when the person asks for something to go. Then do it at once, all of them in one call, without asking them: the app asks when it has to.",
            "parameters": [
                "type": "object",
                "properties": ["pages": ["type": "array", "items": ["type": "string"], "description": "The ids of all the pages to throw away."]],
                "required": ["pages"],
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
        [
            "name": "edit_block",
            "description": "Changes one existing block of a page: rewrites its words (a code block's code, whole), changes its type, or checks a to-do. Point at it with the id in brackets from the open page or read_page. Text with several lines becomes that block plus new blocks right after it. Defaults to the open page. The person can undo it from its card.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": ["type": "string", "description": "Page id; omit for the open page."],
                    "block": ["type": "string", "description": "The block's id in brackets, like a3f9c."],
                    "text": ["type": "string", "description": "The block's new words, whole (not only the changed part). **bold**, *italic* and ==highlight== become formatting. For a table block: the whole table in Markdown."],
                    "type": ["type": "string", "enum": ["paragraph", "heading1", "heading2", "heading3", "bulleted", "numbered", "todo", "toggle", "quote", "callout"]],
                    "checked": ["type": "boolean", "description": "For a to-do: done or not."],
                    "language": ["type": "string", "description": "For a code block: its language."],
                ],
                "required": ["block"],
            ],
        ],
        [
            "name": "insert_blocks",
            "description": "Inserts new blocks right after a given block, or at the top of the page. For the end of a page use add_blocks. Defaults to the open page.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": ["type": "string", "description": "Page id; omit for the open page."],
                    "after": ["type": "string", "description": "The id of the block they go after, or \"top\"."],
                    "blocks": blocksSchema,
                ],
                "required": ["after", "blocks"],
            ],
        ],
        [
            "name": "delete_blocks",
            "description": "Removes blocks from a page: sentences, list items, headings, to-dos, photos. What is indented under a heading or toggle stays unless you list it too. Defaults to the open page. The person can undo it from its card.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": ["type": "string", "description": "Page id; omit for the open page."],
                    "blocks": ["type": "array", "items": ["type": "string"], "description": "The ids of the blocks to remove."],
                ],
                "required": ["blocks"],
            ],
        ],
        [
            "name": "move_blocks",
            "description": "Moves blocks (keeping their order) to right after another block, or to the top. Use it to reorder or regroup a page. Defaults to the open page.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": ["type": "string", "description": "Page id; omit for the open page."],
                    "blocks": ["type": "array", "items": ["type": "string"], "description": "The ids of the blocks to move."],
                    "after": ["type": "string", "description": "The id of the block they go after, or \"top\"."],
                ],
                "required": ["blocks", "after"],
            ],
        ],
        [
            "name": "write_page",
            "description": "Rewrites a page's whole content, in place, with the blocks you give. Use it to fix or finish a file or document you wrote: never create a second copy or add a corrected version below. Defaults to the open page. The person can undo it from its card.",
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
            "name": "replace_text",
            "description": "Replaces a word or phrase wherever it appears in a page (ignoring case and accents), keeping the rest of each block and its formatting. An empty replacement deletes the words. Good for fixing a name, a term or a repeated mistake. Defaults to the open page.",
            "parameters": [
                "type": "object",
                "properties": [
                    "page": ["type": "string", "description": "Page id; omit for the open page."],
                    "find": ["type": "string", "description": "The exact words to find."],
                    "replace": ["type": "string", "description": "The words to put instead; empty to delete them."],
                    "all": ["type": "boolean", "description": "Every time it appears (default) or only the first."],
                ],
                "required": ["find", "replace"],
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
                    "enum": ["paragraph", "heading2", "heading3", "bulleted", "numbered", "todo", "toggle", "quote", "callout", "table", "code", "image"],
                ],
                "language": ["type": "string", "description": "For code: swift, python, javascript, json… The text is then the code itself, whole, without ``` fences."],
                "text": ["type": "string", "description": "One block's words, without a leading \"- \" or \"## \". **bold**, *italic* and ==highlight== become formatting. For table: the whole table in Markdown. For image: what it shows."],
                "image": imageField,
                "draw": drawField,
                "answer": ["type": "string", "description": "For toggle: the text hidden inside (for example the answer to a study question)."],
                "due": ["type": "string", "description": "For todo: due day, yyyy-MM-dd."],
            ],
            "required": ["type"],
        ],
    ]

    // MARK: - Reading tools

    func searchNotes(_ query: String) -> JSONValue {
        let terms = Self.fold(query).split(separator: " ").map(String.init).filter { !$0.isEmpty }
        // Rows of databases are searched too: a topic is often a row ("Tema 3" in a syllabus).
        let pages = documentPages() + searchableRows()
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
            var result: [String: JSONValue] = [
                "id": .string(entry.page.uuid.uuidString),
                "path": .string(path(of: entry.page)),
                "snippet": .string(snippet(of: entry.page, terms: terms)),
            ]
            if entry.page.kind == .row {
                result["kind"] = "database row"
                if let database = entry.page.rowOf?.hostPage { result["database"] = .string(database.title) }
            }
            if isBlank(entry.page) {
                result["empty"] = true
                result["note"] = "This page exists but has nothing written in it."
            }
            return .object(result)
        }
        var response: [String: JSONValue] = ["results": .array(results)]
        if results.isEmpty { response["note"] = "No page or database row matches. Try fewer or other words before saying it isn't there." }
        return .object(response)
    }

    /// Rows of live databases, for search.
    func searchableRows() -> [Page] {
        let row = PageKind.row.rawValue
        let descriptor = FetchDescriptor<Page>(predicate: #Predicate { $0.trashedAt == nil && $0.kindRaw == row })
        return ((try? repository.context.fetch(descriptor)) ?? []).filter { page in
            page.rowOf?.hostPage.map { !$0.isTrashed } == true
        }
    }

    /// Nothing written on the page and nothing under it: it exists, but is empty.
    func isBlank(_ page: Page) -> Bool {
        page.kind != .database && repository.hasNoContent(page) && page.visibleChildren.isEmpty
    }

    /// How much of a page is read at a time.
    private static let pagePart = 16_000

    func readPage(_ reference: String?, part: Int = 1, find: String? = nil) -> Outcome {
        guard let page = findPage(reference) else {
            return Outcome(response: ["error": "No page matches that id or title."])
        }
        var content = outline(of: page, withRefs: true)
        // Last, so the notes made of it always come first.
        for block in page.orderedBlocks where block.type == .meeting && !block.meeting.lines.isEmpty {
            content += "\n\nWhat was said in the meeting:\n" + block.meeting.timedText
        }
        // Only where some words are, with what's around them: a meeting of an hour isn't read whole for a line.
        if let find, !find.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let near = LineFind.around(find, in: content, most: Self.pagePart / 2)
            guard near.count > 0 else { return Outcome(response: ["id": .string(page.uuid.uuidString), "path": .string(path(of: page)), "note": "Those words aren't in it. Try others, or read it without find."]) }
            return Outcome(response: ["id": .string(page.uuid.uuidString), "path": .string(path(of: page)), "found": .number(Double(near.count)), "content": .string(near.text)])
        }
        let parts = max(1, (content.count + Self.pagePart - 1) / Self.pagePart), part = min(max(part, 1), parts)
        let subpages: [JSONValue] = page.visibleChildren.map { child in
            ["id": .string(child.uuid.uuidString), "title": .string(child.title)]
        }
        var response: [String: JSONValue] = [
            "id": .string(page.uuid.uuidString),
            "path": .string(path(of: page)),
            "subpages": .array(subpages),
            "content": .string(String(content.dropFirst((part - 1) * Self.pagePart).prefix(Self.pagePart))),
        ]
        if parts > 1 {
            response["part"] = .number(Double(part))
            response["parts"] = .number(Double(parts))
            if part < parts { response["more"] = .string("It goes on: read part \(part + 1) if what you need isn't here.") }
        }
        if page.kind == .row, let database = page.rowOf?.hostPage {
            response["kind"] = "database row"
            response["database"] = .string(database.title)
        }
        if isBlank(page) {
            response["empty"] = true
            response["note"] = "This page exists but has nothing written in it yet. Say so; don't write as if it had content."
        }
        return Outcome(response: .object(response))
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
            if let minutes = block.plannedMinutes { entry["minutes"] = .number(Double(minutes)) }
            if let rule = block.repeatRule { entry["repeat"] = .string(rule.string) }
            if block.isAlarm { entry["alarm"] = true }
            if let priority = block.priority { entry["priority"] = .string(priority.rawValue) }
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
        // Never a second page of the same name in the same place: the model is sent to the one
        // that exists, to change it.
        let siblings = parent?.visibleChildren ?? documentPages().filter { $0.parent == nil }
        if let existing = siblings.first(where: { Self.fold($0.title) == Self.fold(title) }) {
            return Outcome(response: [
                "error": .string("A page called “\(existing.title)” already exists here. Don't make another: read_page it, then change it with edit_block, or rewrite it whole with write_page."),
                "existing_page_id": .string(existing.uuid.uuidString),
            ])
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
        var response: [String: JSONValue] = [
            "created_page_id": .string(page.uuid.uuidString),
            "blocks": .number(Double(blocks.count)),
            "written": .string(written(blocks, in: page)),
            "check": Self.check(page).response,
        ]
        // An empty page inside a bigger page is usually a folder: say how files go in it.
        if blocks.isEmpty, parent != nil {
            response["note"] = .string("An empty page. To put a code project's files in it, write_file with its id as project, or with paths inside it like “\(title)/index.html”.")
        }
        return Outcome(response: .object(response), change: change, written: Self.worded(blocks))
    }

    /// Those of the blocks that have words, in order.
    static func worded(_ blocks: [Block]) -> [UUID] {
        blocks.filter { !$0.plainText.isEmpty }.map(\.uuid)
    }

    /// What's written among a presentation's slides would never be seen.
    static let notWords: JSONValue = ["error": "That's a presentation: change its slides with edit_slides (their pictures too)."]

    func addBlocks(_ args: JSONValue) -> Outcome {
        guard let page = findPage(args["page"]?.stringValue) ?? openPage else {
            return Outcome(response: ["error": "No page is open; pass a page id."])
        }
        guard page.deckBlock == nil else { return Outcome(response: Self.notWords) }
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
        return Outcome(response: [
            "page_id": .string(page.uuid.uuidString),
            "added": .number(Double(blocks.count)),
            "written": .string(written(blocks, in: page)),
            "check": Self.check(page).response,
        ], change: change, written: Self.worded(blocks))
    }

    func createTask(_ args: JSONValue) -> Outcome {
        let text = (args["text"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return Outcome(response: ["error": "The to-do needs text."]) }
        let dueText = args["due"]?.stringValue ?? ""
        let due = DueDay(string: dueText)
        if !dueText.isEmpty && due == nil {
            return Outcome(response: ["error": "Due must be yyyy-MM-dd."])
        }
        if let due, let refusal = pastDayRefusal(due, args: args) {
            return Outcome(response: ["error": .string(refusal)])
        }
        let reminderText = args["reminder"]?.stringValue ?? ""
        let reminder = ReminderTime(string: reminderText)
        if !reminderText.isEmpty && reminder == nil {
            return Outcome(response: ["error": "Reminder must be HH:mm."])
        }
        let minutes = (args["minutes"]?.intValue).flatMap { $0 > 0 ? $0 : nil }
        if minutes != nil && reminder == nil {
            return Outcome(response: ["error": .string(Self.lengthNeedsTime)])
        }
        let repeatText = args["repeat"]?.stringValue ?? ""
        let rule = Self.repeatRule(repeatText)
        if !repeatText.isEmpty && rule == nil {
            return Outcome(response: ["error": "Repeat must be daily, weekdays, weekly or monthly."])
        }
        let priorityText = args["priority"]?.stringValue ?? ""
        let priority = TaskPriority(word: priorityText)
        if !["", "none"].contains(priorityText), priority == nil {
            return Outcome(response: ["error": "Priority must be high, medium or low."])
        }

        var createdPages: [UUID] = []
        let page: Page
        if let named = args["page"]?.stringValue, !named.isEmpty, findPage(named) == nil {
            return Outcome(response: ["error": "No page matches that id or title."])
        }
        if let found = taskPage(args) {
            page = found
        } else {
            page = repository.createPage(title: Self.tasksPageTitle, icon: "list-todo")
            createdPages.append(page.uuid)
        }

        let block = repository.appendBlock(to: page, type: .todo, text: text)
        if let due { repository.setDue(block, due) }
        if let reminder { repository.setReminder(block, reminder, now: now, calendar: calendar) }
        if let minutes { repository.setPlannedMinutes(block, minutes) }
        if let priority { repository.setPriority(block, priority) }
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
            createdBlockIDs: [block.uuid]
        )
        var response: [String: JSONValue] = [
            "id": .string(block.uuid.uuidString),
            "page_id": .string(page.uuid.uuidString),
            "page": .string(page.title),
        ]
        if let day = block.dueDay {
            response["due"] = .string(day.string)
            response["due_day"] = .string(dayLine(day))
        }
        if let time = block.reminderTime { response["reminder"] = .string(time.string) }
        if let minutes = block.plannedMinutes { response["minutes"] = .number(Double(minutes)) }
        if let rule = block.repeatRule { response["repeat"] = .string(rule.string) }
        if let priority = block.priority { response["priority"] = .string(priority.rawValue) }
        if let note = passedReminderNote(block) { response["warning"] = .string(note) }
        return Outcome(response: .object(response), change: change, written: [block.uuid])
    }

    static let lengthNeedsTime = "How long it takes needs a time: give reminder too."

    /// The page a new to-do goes to: the one named, else the list of loose to-dos, as everywhere in
    /// the app. Never the page that happens to be open. `nil` when the list has to be made.
    func taskPage(_ args: JSONValue) -> Page? {
        // Among a presentation's slides a to-do would never be seen: it goes with the loose ones.
        if let reference = args["page"]?.stringValue, !reference.isEmpty, let found = findPage(reference), found.deckBlock == nil { return found }
        if let projectPage, !isInRoom, projectPage.deckBlock == nil, canEdit(projectPage) { return projectPage }
        return documentPages().first { $0.parent == nil && $0.title == Self.tasksPageTitle && canEdit($0) }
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
            return Outcome(response: ["error": "Nothing to change: give done, text, due, reminder, minutes, repeat, priority or alarm with a new value."])
        }
        let previous = snapshot(of: block)
        if let text = changes["text"] { repository.setText(block, text) }
        if let due = changes["due"] { repository.setDue(block, DueDay(string: due)) }
        if let reminder = changes["reminder"] {
            repository.setReminder(block, ReminderTime(string: reminder), now: now, calendar: calendar)
        }
        if let minutes = changes["minutes"] { repository.setPlannedMinutes(block, Int(minutes)) }
        if let alarm = changes["alarm"] { repository.setAlarm(block, alarm == "true") }
        if let priority = changes["priority"] { repository.setPriority(block, TaskPriority(rawValue: priority)) }
        if let rule = changes["repeat"] {
            repository.setRepeat(block, RepeatRule(string: rule), today: today, calendar: calendar)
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
        if let day = block.dueDay {
            response["due"] = .string(day.string)
            response["due_day"] = .string(dayLine(day))
        }
        if let time = block.reminderTime { response["reminder"] = .string(time.string) }
        if let minutes = block.plannedMinutes { response["minutes"] = .number(Double(minutes)) }
        if let rule = block.repeatRule { response["repeat"] = .string(rule.string) }
        if let priority = block.priority { response["priority"] = .string(priority.rawValue) }
        if block.isAlarm { response["alarm"] = true }
        if let note = passedReminderNote(block) { response["warning"] = .string(note) }
        return Outcome(response: .object(response), change: change, written: changes["text"] == nil ? [] : [block.uuid])
    }

    func trashPage(_ args: JSONValue) -> Outcome {
        let asked = pageList(args["pages"]) + pageList(args["page"]), pages = pagesToTrash(args)
        guard let first = pages.first else {
            let isRow = asked.contains { findPage($0)?.kind == .row }
            return Outcome(response: ["error": .string(isRow ? "That's a row of a database: use delete_rows." : "No page matches that id or title. It may be in the Trash already.")])
        }
        let missing = asked.filter { findPage($0) == nil }
        pages.forEach(repository.trash)
        var change = AssistantChange(kind: .trashedPage, pageID: first.uuid, pageTitle: first.title)
        change.otherPageIDs = pages.dropFirst().map(\.uuid)
        if pages.count > 1 { change.detail = pages.map(\.title).filter { !$0.isEmpty }.joined(separator: ", ") }
        var response: [String: JSONValue] = ["trashed": .array(pages.map { .string($0.title.isEmpty ? "Untitled" : $0.title) }), "trashed_page_ids": .array(pages.map { .string($0.uuid.uuidString) }), "restorable_days": 30]
        if !missing.isEmpty { response["not_found"] = .array(missing.map { .string($0) }) }
        return Outcome(response: .object(response), change: change)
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
        let parent = questions.lazy.compactMap(\.sourcePageID).compactMap { repository.page(with: $0) }.first { !$0.isTrashed && $0.kind != .row && canEdit($0) }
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

    // MARK: - Editing tools

    /// The kinds of block Jot writes text into.
    static let textTypes: Set<BlockType> = [.paragraph, .heading1, .heading2, .heading3, .bulleted, .numbered, .todo, .toggle, .quote, .callout]

    func editBlock(_ args: JSONValue) -> Outcome {
        editing(args) { page in
            let block = try resolve(args["block"]?.stringValue, in: page)
            var type = block.type
            if let name = args["type"]?.stringValue, !name.isEmpty {
                guard let new = BlockType(rawValue: name), Self.textTypes.contains(new) else {
                    throw ToolFailure("Type must be one of: \(Self.textTypes.map(\.rawValue).sorted().joined(separator: ", ")).")
                }
                guard Self.textTypes.contains(block.type) else { throw ToolFailure("That block isn't text: it can only be moved or deleted.") }
                type = new
            }
            var inserted: [Block] = []
            if let text = args["text"]?.stringValue {
                if block.type == .code {
                    // Code is replaced whole, as written: no Markdown, no splitting into lines.
                    repository.setText(block, Self.unfenced(text))
                    if let language = args["language"]?.stringValue.flatMap(CodeLanguage.init(fence:)) { repository.setCodeLanguage(block, language) }
                } else if block.type == .table {
                    guard let table = TableContent(markdown: text) else { throw ToolFailure("For a table, give the whole table in Markdown.") }
                    repository.setTable(block, table)
                } else {
                    guard Self.textTypes.contains(block.type) else { throw ToolFailure("That block isn't text: it can only be moved or deleted.") }
                    let lines = MarkdownBlocks.lines(text, as: type).filter { $0.type != .table }
                    let first = lines.first ?? MarkdownBlocks.Line(type: type, text: "")
                    // A Markdown mark the model wrote ("## …") says the type, unless it gave one.
                    if args["type"]?.stringValue == nil, Self.textTypes.contains(first.type) { type = first.type }
                    repository.setText(block, first.text, rich: first.rich)
                    if block.type == .code || first.type == .code, let language = first.language { repository.setCodeLanguage(block, language) }
                    if lines.count > 1 {
                        var cursor: Block? = block
                        for line in lines.dropFirst().prefix(100) {
                            let lineType = Self.textTypes.contains(line.type) ? line.type : .paragraph
                            let new = repository.insertBlock(in: page, after: cursor, type: lineType, text: line.text, indent: block.indent + line.indent)
                            if !line.rich.isEmpty { repository.setText(new, line.text, rich: line.rich) }
                            if line.isChecked { repository.setChecked(new, true) }
                            if let language = line.language { repository.setCodeLanguage(new, language) }
                            inserted.append(new)
                            cursor = new
                        }
                    }
                }
            }
            if type != block.type { repository.setType(block, type) }
            if let checked = args["checked"]?.boolValue, block.type == .todo, checked != block.isChecked {
                repository.setChecked(block, checked)
            }
            return ["edited": .number(Double(1 + inserted.count))]
        }
    }

    func insertBlocks(_ args: JSONValue) -> Outcome {
        editing(args) { page in
            let anchor = try anchor(args["after"]?.stringValue, in: page)
            let specs = args["blocks"]?.arrayValue ?? []
            guard !specs.isEmpty else { throw ToolFailure("No blocks to insert.") }
            let blocks = write(specs, to: page, at: .after(anchor))
            return ["inserted": .number(Double(blocks.count))]
        }
    }

    func deleteBlocks(_ args: JSONValue) -> Outcome {
        editing(args) { page in
            let references = (args["blocks"]?.arrayValue ?? []).compactMap(\.stringValue)
            guard !references.isEmpty else { throw ToolFailure("Say which blocks: their ids in brackets.") }
            let blocks = try resolveAll(references, in: page)
            for block in blocks { repository.deleteBlock(block) }
            return ["deleted": .number(Double(blocks.count))]
        }
    }

    func moveBlocks(_ args: JSONValue) -> Outcome {
        editing(args) { page in
            let references = (args["blocks"]?.arrayValue ?? []).compactMap(\.stringValue)
            guard !references.isEmpty else { throw ToolFailure("Say which blocks: their ids in brackets.") }
            let moving = try resolveAll(references, in: page)
            let anchor = try anchor(args["after"]?.stringValue, in: page)
            if let anchor, moving.contains(where: { $0.uuid == anchor.uuid }) {
                throw ToolFailure("A block can't go after itself: pick a block outside the ones you move.")
            }
            let order = page.orderedBlocks.map(\.uuid)
            var previous = anchor
            for block in moving.sorted(by: { (order.firstIndex(of: $0.uuid) ?? 0) < (order.firstIndex(of: $1.uuid) ?? 0) }) {
                repository.place(block, after: previous)
                previous = block
            }
            return ["moved": .number(Double(moving.count))]
        }
    }

    /// Replaces a page's whole content with new blocks: rewriting a file or a document, in
    /// place, as one edit with Undo.
    func writePage(_ args: JSONValue) -> Outcome {
        editing(args) { page in
            let specs = args["blocks"]?.arrayValue ?? []
            guard !specs.isEmpty else { throw ToolFailure("Give the page's new blocks, whole.") }
            // How its paper is set up stays: only the words are new.
            for block in page.orderedBlocks where block.type != .paper { repository.deleteBlock(block) }
            let blocks = write(specs, to: page)
            return ["written": .string(written(blocks, in: page)), "blocks": .number(Double(blocks.count))]
        }
    }

    func replaceText(_ args: JSONValue) -> Outcome {
        editing(args) { page in
            let find = args["find"]?.stringValue ?? ""
            guard !find.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ToolFailure("Say what to find.") }
            let replacement = args["replace"]?.stringValue ?? ""
            let all = args["all"]?.boolValue ?? true
            var count = 0
            for block in page.orderedBlocks where Self.textTypes.contains(block.type) || block.type == .code {
                var ranges = TextFind.ranges(of: find, in: block.plainText)
                guard !ranges.isEmpty else { continue }
                if !all { ranges = [ranges[0]] }
                let (text, rich) = TextFind.replacing(ranges, in: block.plainText, rich: block.rich, with: replacement)
                repository.setText(block, text, rich: rich)
                count += ranges.count
                if !all { break }
            }
            guard count > 0 else {
                throw ToolFailure("“\(find)” isn't in the page. Read it again for the exact words, or use edit_block.")
            }
            return ["replaced": .number(Double(count))]
        }
    }

    /// Runs an edit of a page and makes its card: the page's blocks before this answer's first
    /// edit of it against how they are now. What this call changed goes back to the model, with
    /// the blocks' ids, so it can check its work.
    func editing(_ args: JSONValue, slides: Bool = false, _ work: (Page) throws -> [String: JSONValue]) -> Outcome {
        let reference = args["page"]?.stringValue ?? ""
        guard let page = reference.isEmpty ? openPage : findPage(reference) else {
            return Outcome(response: ["error": .string(reference.isEmpty ? "No page is open; pass a page id." : "No page matches that id or title.")])
        }
        guard page.kind != .database else {
            return Outcome(response: ["error": "That's a database: its rows are pages of their own."])
        }
        guard slides || page.deckBlock == nil else { return Outcome(response: Self.notWords) }
        let before = repository.snapshot(of: page).items
        let baseline = edits.baselines[page.uuid] ?? before
        var response: [String: JSONValue]
        do {
            response = try work(page)
        } catch let failure as ToolFailure {
            return Outcome(response: failure.response)
        } catch {
            return Outcome(response: ["error": .string(error.localizedDescription)])
        }
        repository.refreshPlainText(of: page)
        let after = repository.snapshot(of: page).items
        let now = PageEdit(before: before, after: after)
        response["page_id"] = .string(page.uuid.uuidString)
        response["result"] = .string(summary(of: now, in: page))
        response["check"] = Self.check(page).response
        edits.baselines[page.uuid] = baseline
        let id = edits.changeIDs[page.uuid] ?? UUID()
        edits.changeIDs[page.uuid] = id
        let change = AssistantChange(id: id, kind: .editedPage, pageID: page.uuid, pageTitle: page.title, edit: PageEdit(before: baseline, after: after))
        let old = Dictionary(before.map { ($0.id, $0.text) }, uniquingKeysWith: { first, _ in first })
        var outcome = Outcome(
            response: .object(response),
            change: change,
            written: after.filter { !$0.text.isEmpty && old[$0.id] != $0.text }.map(\.id)
        )
        outcome.touched = now.lines.filter { $0.kind != .removed }.map(\.id)
        return outcome
    }

    /// The objective check of a page after a write: its code blocks checked as code, with no AI.
    /// A page with no code is complete when it has something written on it.
    public static func check(_ page: Page) -> CodeCheck {
        let blocks = page.orderedBlocks
        let code = blocks.filter { $0.type == .code }
        if !code.isEmpty {
            return CodeCheck.check(blocks: code.map { ($0.plainText, $0.codeLanguage ?? .plain) })
        }
        let words = blocks.map(\.plainText).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = blocks.filter { !$0.plainText.trimmingCharacters(in: .whitespaces).isEmpty }.count
        return CodeCheck(lines: lines, problems: words.isEmpty ? ["The page is empty."] : [])
    }

    /// The blocks a call wrote, as the page shows them with their ids, so the model can check
    /// its work and fix it with the editing tools.
    private func written(_ blocks: [Block], in page: Page) -> String {
        let refs = BlockRefs.refs(for: page.orderedBlocks.map(\.uuid))
        let text = blocks.map { block -> String in
            let ref = refs[block.uuid].map { "[\($0)] " } ?? ""
            let indent = String(repeating: "  ", count: block.indent)
            return "\(ref)\(indent)\(block.type.rawValue): \(block.type == .table ? block.table.markdown : block.plainText)"
        }
        .joined(separator: "\n")
        return text.count > 3000 ? String(text.prefix(3000)) + "\n…" : text
    }

    /// What one call changed, as lines with the blocks' ids: "+ [a3f9c] new words".
    private func summary(of edit: PageEdit, in page: Page) -> String {
        guard !edit.isEmpty else { return "Nothing changed." }
        let refs = BlockRefs.refs(for: page.orderedBlocks.map(\.uuid))
        let lines = edit.lines.prefix(40).map { line -> String in
            let ref = refs[line.id].map { "[\($0)] " } ?? ""
            switch line.kind {
            case .added: return "+ \(ref)\(line.after)"
            case .removed: return "- \(line.before)"
            case .changed: return "~ \(ref)\(line.after)"
            case .moved: return "↕ \(ref)\(line.after)"
            }
        }
        let more = edit.lines.count > 40 ? "\n… and \(edit.lines.count - 40) more." : ""
        return String(lines.joined(separator: "\n").prefix(4000)) + more
    }

    /// A block of the page by its short id (or whole id), else by its exact words.
    func resolve(_ reference: String?, in page: Page) throws -> Block {
        let reference = (reference ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reference.isEmpty else { throw ToolFailure("Say which block: its id in brackets.") }
        let blocks = page.orderedBlocks
        if let id = BlockRefs.match(reference, in: blocks.map(\.uuid)), let block = blocks.first(where: { $0.uuid == id }) {
            return block
        }
        let folded = Self.fold(reference)
        let byText = blocks.filter { !$0.plainText.isEmpty && Self.fold($0.plainText) == folded }
        if byText.count == 1 { return byText[0] }
        throw ToolFailure("No block “\(reference)” in this page. Use the ids in brackets from read_page.")
    }

    /// All the blocks, or an error naming those not found (and nothing is done).
    func resolveAll(_ references: [String], in page: Page) throws -> [Block] {
        var found: [Block] = []
        var missing: [String] = []
        for reference in references.prefix(300) {
            if let block = try? resolve(reference, in: page) {
                if !found.contains(where: { $0.uuid == block.uuid }) { found.append(block) }
            } else {
                missing.append(reference)
            }
        }
        guard missing.isEmpty else {
            throw ToolFailure("Not found: \(missing.prefix(10).joined(separator: ", ")). Nothing was changed; read the page for the ids.")
        }
        return found
    }

    /// Where blocks go: after a block, or at the top ("top", "start" or nothing).
    func anchor(_ reference: String?, in page: Page) throws -> Block? {
        let reference = (reference ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if reference.isEmpty || ["top", "start", "beginning"].contains(reference.lowercased()) { return nil }
        if ["end", "bottom"].contains(reference.lowercased()) { return page.orderedBlocks.last }
        return try resolve(reference, in: page)
    }

    // MARK: - Documents

    /// A PDF or photo in the person's pages, for Jot to read: its file, not yet its text.
    public struct DocumentSource: Sendable {
        public var id: UUID
        public var name: String
        public var kind: JotDocument.Kind
        public var data: Data
    }

    /// The PDF or image a reference names: its short id (as the page shows it) or its file's
    /// name. Only those in pages that aren't in the Trash.
    public func documentSource(_ reference: String) -> DocumentSource? {
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let assets = ((try? repository.context.fetch(FetchDescriptor<Asset>())) ?? []).filter { asset in
            guard asset.kind == .pdf || asset.kind == .image else { return false }
            return (asset.blocks ?? []).contains { block in block.page.map { !$0.isTrashed } ?? false }
        }
        let folded = Self.fold(trimmed)
        let asset = assets.first { !$0.filename.isEmpty && Self.fold($0.filename) == folded }
            ?? BlockRefs.match(trimmed, in: assets.map(\.uuid)).flatMap { id in assets.first { $0.uuid == id } }
        guard let asset else { return nil }
        return DocumentSource(
            id: asset.uuid,
            name: asset.filename.isEmpty ? (asset.kind == .pdf ? "PDF" : "Photo") : asset.filename,
            kind: asset.kind == .pdf ? .pdf : .photo,
            data: asset.data
        )
    }

    // MARK: - Reviews

    public enum ReviewOutcome {
        case ready(EditReview)
        /// The call can't be shown: this goes back to the model.
        case failed(JSONValue)
    }

    /// The suggestions of a `suggest_edits` call, checked against the page: each points at a
    /// block that is there and changes it. Unknown blocks and suggestions that change nothing
    /// are left out.
    public func review(_ args: JSONValue) -> ReviewOutcome {
        let reference = args["page"]?.stringValue ?? ""
        guard let page = reference.isEmpty ? openPage : findPage(reference), page.kind != .database else {
            return .failed(["error": .string(reference.isEmpty ? "No page is open; pass a page id." : "No page matches that id or title.")])
        }
        guard canEdit(page) else { return .failed(["error": .string(Self.lookOnly(page))]) }
        var suggestions: [EditReview.Suggestion] = []
        var used = Set<UUID>()
        for value in args["suggestions"]?.arrayValue ?? [] {
            guard let block = try? resolve(value["block"]?.stringValue, in: page), !used.contains(block.uuid) else { continue }
            let remove = value["remove"]?.boolValue ?? false
            let text = value["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            if !remove {
                guard let text, !text.isEmpty, text != block.plainText, Self.textTypes.contains(block.type) else { continue }
            }
            used.insert(block.uuid)
            suggestions.append(EditReview.Suggestion(
                id: suggestions.count,
                blockID: block.uuid,
                before: block.plainText,
                after: remove ? nil : text,
                reason: String((value["reason"]?.stringValue ?? "").prefix(80))
            ))
            if suggestions.count == EditReview.maxSuggestions { break }
        }
        guard !suggestions.isEmpty else {
            return .failed(["error": "No suggestion could be used: each needs a block id from the page in brackets and new text that differs (or remove: true). If the page needs no change, say so in one short line."])
        }
        return .ready(EditReview(
            pageID: page.uuid,
            pageTitle: page.title,
            summary: String((args["summary"]?.stringValue ?? "").prefix(400)),
            suggestions: suggestions
        ))
    }

    /// Makes the accepted suggestions, as one edit of the page with one card.
    public func apply(_ review: EditReview, accepted: Set<Int>) -> Outcome {
        if let page = repository.page(with: review.pageID), !canEdit(page) {
            return Outcome(response: ["error": .string(Self.lookOnly(page))])
        }
        var change: AssistantChange?
        var written: [UUID] = []
        var missing = 0
        let page = JSONValue.string(review.pageID.uuidString)
        for suggestion in review.suggestions where accepted.contains(suggestion.id) {
            let block = JSONValue.string(suggestion.blockID.uuidString)
            let outcome = if let after = suggestion.after {
                editBlock(["page": page, "block": block, "text": .string(after)])
            } else {
                deleteBlocks(["page": page, "blocks": [block]])
            }
            written += outcome.written
            if let made = outcome.change { change = made } else { missing += 1 }
        }
        var response = review.response(accepted: accepted)
        if missing > 0, case .object(var object) = response {
            object["not_found"] = .number(Double(missing))
            response = .object(object)
        }
        return Outcome(response: response, change: change, written: written)
    }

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
            if let day = DueDay(string: dueText), day != block.dueDay, let refusal = pastDayRefusal(day, args: args) {
                return .failure(ToolFailure(refusal))
            }
            if dueText != (block.dueDay?.string ?? "") { changes["due"] = dueText }
        }
        if let reminderText = args["reminder"]?.stringValue?.trimmingCharacters(in: .whitespaces) {
            let time = ReminderTime(string: reminderText)
            if !reminderText.isEmpty, time == nil { return .failure(ToolFailure("Reminder must be HH:mm, or empty to remove it.")) }
            if (time?.string ?? "") != (block.reminderTime?.string ?? "") { changes["reminder"] = time?.string ?? "" }
        }
        // The day and time it will have, for what hangs on them.
        let time = changes["reminder"].map { ReminderTime(string: $0) } ?? (changes["due"] == "" ? nil : block.reminderTime)
        let day = changes["due"].map { DueDay(string: $0) } ?? block.dueDay
        if let given = args["minutes"], given != .null {
            guard let count = given.stringValue == "" ? 0 : given.intValue else { return .failure(ToolFailure("Minutes must be a number, or 0 to remove them.")) }
            if count > 0, time == nil { return .failure(ToolFailure(Self.lengthNeedsTime)) }
            let minutes = count > 0 ? min(max(count, 15), 24 * 60) : nil
            if minutes != block.plannedMinutes { changes["minutes"] = minutes.map(String.init) ?? "" }
        }
        if let alarm = args["alarm"]?.boolValue, alarm != block.isAlarm {
            if alarm, time == nil { return .failure(ToolFailure("An alarm needs a time: give reminder too.")) }
            changes["alarm"] = alarm ? "true" : "false"
        }
        if let text = args["priority"]?.stringValue {
            let priority = TaskPriority(word: text)
            if !["", "none"].contains(text), priority == nil { return .failure(ToolFailure("Priority must be high, medium, low, or none to remove it.")) }
            if priority != block.priority { changes["priority"] = priority?.rawValue ?? "" }
        }
        if let repeatText = args["repeat"]?.stringValue?.trimmingCharacters(in: .whitespaces) {
            if repeatText.isEmpty {
                if block.repeatRule != nil { changes["repeat"] = "" }
            } else {
                guard let rule = Self.repeatRule(repeatText) else { return .failure(ToolFailure("Repeat must be daily, weekdays, weekly or monthly, or empty to stop it.")) }
                let start = day ?? time.map(firstDay(for:)) ?? (rule == .weekdays ? rule.first(onOrAfter: today, calendar: calendar) : today)
                let anchored = rule.anchored(to: start, calendar: calendar)
                if anchored != block.repeatRule { changes["repeat"] = anchored.string }
            }
        }
        return .success(changes)
    }

    /// The day a time with no day falls on: today if it's still ahead, else tomorrow.
    func firstDay(for time: ReminderTime) -> DueDay {
        time.date(on: today, calendar: calendar) > now ? today : today.adding(days: 1, calendar: calendar)
    }

    private func snapshot(of block: Block) -> TaskSnapshot {
        TaskSnapshot(
            text: block.plainText,
            isChecked: block.isChecked,
            due: block.dueDay?.string,
            reminder: block.reminderTime?.string,
            repeatRule: block.repeatRule?.string,
            minutes: block.plannedMinutes,
            isAlarm: block.isAlarm,
            priority: block.priority?.rawValue ?? ""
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
        if let isAlarm = previous.isAlarm {
            block.isAlarm = isAlarm
            block.plannedMinutes = previous.minutes
        }
        if let priority = previous.priority { block.priority = TaskPriority(rawValue: priority) }
        block.updatedAt = .now
        if let page = block.page { repository.refreshPlainText(of: page) }
    }

    // MARK: - Project

    /// The tools that change the person's pages.
    public static let writingTools: Set<String> = Set<String>([
        "create_page", "add_blocks", "create_task", "update_task", "trash_page", "rename_page", "move_page",
        "edit_block", "insert_blocks", "delete_blocks", "move_blocks", "replace_text", "write_page", "write_file",
        "make_folder", "set_look", "set_favorite", "place_page", "duplicate_page", "restore_page", "spread_late",
        "make_spreadsheet", "write_cells", "add_chart", placeImageTool, documentTool, paperTool, deckTool, slidesTool, boardTool,
    ]).union(databaseTools).union(shapingTools)

    var projectPage: Page? {
        guard let project, let page = repository.page(with: project), !page.isTrashed else { return nil }
        return page
    }

    /// True when the page is the project or inside it.
    func isInProject(_ page: Page, project: Page) -> Bool {
        page.uuid == project.uuid || page.ancestors.contains { $0.uuid == project.uuid }
    }

    /// The page a writing call lands in, as the person would see it: for a new page, its
    /// parent; for a to-do change, the to-do's page.
    public func target(of name: String, _ args: JSONValue) -> Page? {
        switch name {
        case "create_page", "make_folder", "make_spreadsheet", Self.documentTool, Self.deckTool:
            return findPage(args["parent"]?.stringValue)
        case Self.boardTool:
            return findPage(args[growsBoard(name, args) ? "page" : "parent"]?.stringValue)
        case "create_database":
            if let host = args["in_page"]?.stringValue, !host.isEmpty { return databaseHost(host) }
            return findPage(args["parent"]?.stringValue)
        case "create_task":
            return taskPage(args)
        case "spread_late", Self.replaceAllTool:
            return nil
        case Self.mergeTool:
            return shapes(name, args).first
        case "restore_page":
            if case .success(let page) = findTrashed(args["page"]?.stringValue) { return page }
            return nil
        case "write_file":
            return existingFile(args) ?? resolveProject(args)
        case "update_task":
            if case .success(let block) = findTask(args["task"]?.stringValue, page: args["page"]?.stringValue) { return block.page }
            return nil
        case _ where Self.databaseTools.contains(name):
            return findDatabase(args["database"]?.stringValue)
        default:
            return findPage(args["page"]?.stringValue) ?? openPage
        }
    }

    /// Why a writing call is refused while the job has a project, or nil when it may go on.
    func scopeRefusal(_ name: String, _ args: JSONValue, project: Page) -> String? {
        guard Self.writingTools.contains(name) else { return nil }
        let outside = "is outside this job's project “\(project.title)” (\(project.uuid.uuidString)). Work only inside it: read its pages with read_page and change those."
            + (isInRoom ? " The person asked from inside it: nothing else is touched." : " If the person asked for something elsewhere, call update_plan with that page as the project first.")
        if let page = target(of: name, args), !isInProject(page, project: project) {
            return "“\(page.title)” " + outside
        }
        if name == "move_page", let parent = findPage(args["parent"]?.stringValue), !isInProject(parent, project: project) {
            return "“\(parent.title)” " + outside
        }
        if name == "place_page", let beside = findPage(args["before"]?.stringValue) ?? findPage(args["after"]?.stringValue),
           beside.uuid == project.uuid || !isInProject(beside, project: project) {
            return "“\(beside.title)” " + outside
        }
        if name == "make_folder", let page = pageList(args["pages"]).lazy.compactMap({ findPage($0) }).first(where: { !isInProject($0, project: project) }) {
            return "“\(page.title)” " + outside
        }
        if let page = shapes(name, args).first(where: { !isInProject($0, project: project) }) { return "“\(page.title)” " + outside }
        if name == "create_page", project.uuid.uuidString != args["parent"]?.stringValue, findPage(args["parent"]?.stringValue) == nil {
            return "The parent page doesn't exist. Use the project's id or one of its pages."
        }
        return nil
    }

    // MARK: - Rights

    static func lookOnly(_ page: Page) -> String {
        "“\(page.title)” is shared with the person only to look at: it can't be changed. Say so."
    }

    static func staysPut(_ page: Page) -> String {
        "“\(page.title)” was shared by someone else: it can't be moved or deleted. Say so."
    }

    /// Why a writing call is refused because of a page the person may not change, or `nil`.
    func rightsRefusal(_ name: String, _ args: JSONValue) -> String? {
        guard Self.writingTools.contains(name) else { return nil }
        var changing = [target(of: name, args)]
        var moving: [Page?] = []
        switch name {
        case "trash_page":
            moving = pagesToTrash(args)
        case "move_page":
            moving = [findPage(args["page"]?.stringValue)]
            changing.append(findPage(args["parent"]?.stringValue))
        case "place_page":
            moving = [findPage(args["page"]?.stringValue)]
            changing.append((findPage(args["before"]?.stringValue) ?? findPage(args["after"]?.stringValue))?.parent)
        case "duplicate_page":
            changing.append(findPage(args["page"]?.stringValue)?.parent)
        case "make_folder":
            moving = pageList(args["pages"]).map { findPage($0) }
        case Self.mergeTool:
            moving = Array(shapes(name, args).dropFirst())
        default:
            break
        }
        if let page = (changing + moving).lazy.compactMap({ $0 }).first(where: { !canEdit($0) }) { return Self.lookOnly(page) }
        return moving.lazy.compactMap { $0 }.first { !canMove($0) }.map(Self.staysPut)
    }

    /// Page ids or titles given as a list, or as one alone.
    /// What takes something of theirs away: let through together for what's left of a request.
    nonisolated public static let throwingTools: Set<String> = ["trash_page", "delete_rows"]

    /// Several calls to throw pages away, as one.
    nonisolated public static func trashedTogether(_ calls: [JSONValue]) -> JSONValue {
        ["pages": .array(calls.flatMap { args in [args["pages"], args["page"]].compactMap { $0 }.flatMap { $0.arrayValue ?? [$0] } })]
    }

    func pageList(_ value: JSONValue?) -> [String] {
        (value?.arrayValue?.compactMap(\.stringValue) ?? [value?.stringValue].compactMap { $0 }).filter { !$0.isEmpty }
    }

    // MARK: - Helpers

    var openPage: Page? {
        guard let id = openPageID, let page = repository.page(with: id), !page.isTrashed, page.kind != .database else { return nil }
        return page
    }

    func documentPages() -> [Page] {
        repository.livePages().filter { $0.kind != .row && !$0.isTrashed }
    }

    func block(with uuid: UUID) -> Block? {
        var descriptor = FetchDescriptor<Block>(predicate: #Predicate { $0.uuid == uuid })
        descriptor.fetchLimit = 1
        if let block = try? repository.context.fetch(descriptor).first { return block }
        // One that was taken away and came back goes by another id.
        let heir = BlockHeirs.now(uuid)
        return heir == uuid ? nil : block(with: heir)
    }

    /// A page by id, else by exact title (ignoring case and accents).
    public func findPage(_ reference: String?) -> Page? {
        guard let reference = reference?.trimmingCharacters(in: .whitespacesAndNewlines), !reference.isEmpty else { return nil }
        if let id = UUID(uuidString: reference) {
            if let page = repository.page(with: id), !page.isTrashed { return page }
            return nil
        }
        let folded = Self.fold(reference)
        let matches = documentPages().filter { Self.fold($0.title) == folded }
        // Within a project, a title means the project's page of that name, never one elsewhere.
        if let projectPage {
            return matches.filter { isInProject($0, project: projectPage) }.max { $0.updatedAt < $1.updatedAt }
        }
        return matches.max { $0.updatedAt < $1.updatedAt }
    }

    func path(of page: Page) -> String {
        (page.ancestors + [page]).map { $0.title.isEmpty ? "Untitled" : $0.title }.joined(separator: " › ")
    }

    /// The page's blocks as plain lines, the way a person would write them in a text file.
    func outline(of page: Page, withRefs: Bool = false) -> String {
        if page.kind == .database, let database = page.database {
            if withRefs { return databaseOutline(page) }
            let rows = repository.outline(of: database)
            return rows.isEmpty ? "[database with no rows]" : rows
        }
        let describe: (Block) -> String? = { block in
            let indent = String(repeating: "  ", count: block.indent)
            let text = block.plainText
            switch block.type {
            case .paragraph where !block.paragraphLook.isEmpty && !text.isEmpty:
                return "\(indent)\(block.paragraphLook.breaksPage == true ? "[page]\n" : "")\(PaperParagraph(.paragraph, "", look: block.paragraphLook).mark)\(text)"
            case .heading1: return "\(indent)# \(text)"
            case .heading2: return "\(indent)## \(text)"
            case .heading3: return "\(indent)### \(text)"
            case .bulleted: return "\(indent)- \(text)"
            case .numbered: return "\(indent)1. \(text)"
            case .todo:
                var line = "\(indent)- [\(block.isChecked ? "x" : " ")] \(text)"
                var extras: [String] = []
                if let due = block.dueDay { extras.append("due \(due.string)") }
                if let time = block.reminderTime { extras.append("\(block.isAlarm ? "alarm" : "reminder") \(time.string)") }
                if let minutes = block.plannedMinutes { extras.append("\(minutes) min") }
                if let rule = block.repeatRule { extras.append("repeats \(rule.string)") }
                if let priority = block.priority { extras.append("\(priority.rawValue) priority") }
                if !extras.isEmpty { line += " (\(extras.joined(separator: ", ")))" }
                return line
            case .toggle: return "\(indent)▸ \(text)"
            case .quote: return "\(indent)> \(text)"
            case .callout: return "\(indent)[note] \(text)"
            case .code: return "\(indent)```\(block.effectiveCodeLanguage.fenceName)\n\(text)\n```"
            case .divider: return "\(indent)---"
            case .canvas:
                let board = block.board
                if board.items.isEmpty { return "\(indent)[handwriting canvas]" }
                return withRefs ? "\(indent)[a board · add to it or change it with make_board]\n" + board.outline() : board.plainText
            case .image:
                guard let asset = block.asset else { return "\(indent)[image]" }
                return "\(indent)[image\(text.isEmpty ? "" : ": " + text) · doc \(JotDocument.ref(for: asset.uuid))]"
            case .pdf:
                guard let asset = block.asset else { return "\(indent)[PDF]" }
                return "\(indent)[PDF: \(asset.filename) · \(asset.pageCount) pages · doc \(JotDocument.ref(for: asset.uuid))]"
            case .equation: return "\(indent)$$ \(text) $$"
            case .bookmark:
                let bookmark = block.bookmark
                return "\(indent)[link: \(bookmark?.title ?? bookmark?.host ?? "") — \(bookmark?.url ?? "")]"
            case .file: return "\(indent)[file: \(block.asset?.filename ?? "")]"
            case .audio: return "\(indent)[voice recording: \(block.asset?.filename ?? "")]"
            case .tableOfContents: return "\(indent)[table of contents]"
            case .slide:
                let number = (page.slideBlocks.firstIndex { $0.uuid == block.uuid } ?? 0) + 1, slide = block.slide
                return "[slide \(number) · \(slide.layout.rawValue)\(slide.isHidden ? " · hidden" : "")]\n" + slide.markdown
            case .meeting:
                let meeting = block.meeting
                return meeting.isNew ? "\(indent)[a meeting not recorded yet]" : "\(indent)[recorded meeting · \(meeting.began.map { DueDay($0).string } ?? "") · \(Meeting.clock(meeting.seconds))\(meeting.lines.isEmpty ? "" : " · read_page gives what was said")]"
            case .paper: return "[a document on paper · \(Self.describe(block.paperSetup))]"
            case .deck: return "[a presentation · theme \(block.deckSetup.theme.rawValue) · change it with edit_slides]"
            case .columns, .columnBreak: return nil
            case .pageLink:
                let title = block.linkedPageID.flatMap { repository.page(with: $0) }?.title ?? "missing page"
                return "\(indent)[link to page: \(title)]"
            case .databaseEmbed:
                guard let target = block.linkedPageID.flatMap({ repository.page(with: $0) }), let database = target.database else {
                    return "\(indent)[database]"
                }
                if withRefs { return "\(indent)[database: \(target.title) · id \(target.uuid.uuidString)]\n" + databaseOutline(target, limit: 40) }
                let rows = repository.outline(of: database)
                return "\(indent)[database: \(target.title)]" + (rows.isEmpty ? " (no rows)" : "\n" + rows)
            case .table: return block.table.markdown
            case .sheet: return "[spreadsheet]\n" + block.workbook.markdown(maxRows: 60)
            case .paragraph: return text.isEmpty ? nil : "\(indent)\(text)"
            }
        }
        let refs = withRefs ? BlockRefs.refs(for: page.orderedBlocks.map(\.uuid)) : [:]
        return page.orderedBlocks.compactMap { block in
            describe(block).map { line in refs[block.uuid].map { "[\($0)] " + line } ?? line }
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
    private func write(_ specs: [JSONValue], to page: Page, at position: Position = .end) -> [Block] {
        var created: [Block] = []
        // Where the next block goes: after the last one written.
        var cursor: Block? = {
            if case .after(let anchor) = position { return anchor }
            return page.orderedBlocks.last
        }()
        func add(_ type: BlockType, _ text: String, indent: Int = 0, isChecked: Bool = false) -> Block {
            let block: Block
            if case .end = position {
                block = repository.appendBlock(to: page, type: type, text: text, indent: indent, isChecked: isChecked)
            } else {
                block = repository.insertBlock(in: page, after: cursor, type: type, text: text, indent: indent)
                if isChecked { repository.setChecked(block, true) }
            }
            cursor = block
            return block
        }
        func addTable(_ table: TableContent) -> Block {
            let block = repository.insertTable(in: page, after: cursor, content: table)
            cursor = block
            return block
        }
        let allowed: Set<BlockType> = [.paragraph, .heading2, .heading3, .bulleted, .numbered, .todo, .toggle, .quote, .callout, .code]
        func addPicture(_ data: Data, _ words: String, indent: Int = 0) {
            cursor = put(data, in: page, after: cursor, words: words, indent: indent)
            created.append(cursor!)
        }
        let isOnPaper = page.paperBlock != nil
        for spec in specs.prefix(200).flatMap(Self.apart) {
            let text = spec["text"]?.stringValue ?? ""
            let typeName = spec["type"]?.stringValue ?? "paragraph"
            // Its picture is after its words, if it has any of its own.
            let shown = picture(spec["image"])
            if typeName == BlockType.image.rawValue {
                if let shown { addPicture(shown, text) }
                continue
            }
            defer { if let shown { addPicture(shown, "") } }
            // On paper, Markdown says more: headings of every size, sheets, what's centered.
            if isOnPaper, !["table", "code", "todo", "toggle"].contains(typeName) {
                let type = BlockType(rawValue: typeName).flatMap { $0.hasText ? $0 : nil } ?? .paragraph
                for part in PaperMarkdown.parts(text, as: type).prefix(400) {
                    cursor = repository.insertPart(part, in: page, after: cursor)
                    created.append(cursor!)
                }
                continue
            }
            // A table, asked for by name or written as Markdown in any block.
            if typeName == "table" || text.hasPrefix("|"), let table = TableContent(markdown: text) {
                created.append(addTable(table))
                continue
            }
            // Code, whole, in one block: its lines are never read as Markdown.
            if typeName == "code" {
                let block = add(.code, Self.unfenced(text))
                let language = spec["language"]?.stringValue.flatMap(CodeLanguage.init(fence:)) ?? Self.fenceLanguage(text)
                if let language { repository.setCodeLanguage(block, language) }
                created.append(block)
                continue
            }
            let type = BlockType(rawValue: typeName).flatMap { allowed.contains($0) && $0 != .code ? $0 : nil } ?? .paragraph
            let lines = MarkdownBlocks.lines(text, as: type)
            let parts = lines.isEmpty ? [MarkdownBlocks.Line(type: type, text: "")] : lines
            var specBlock: Block?
            for line in parts.prefix(200) {
                if line.type == .table, let table = TableContent(markdown: line.text) {
                    created.append(addTable(table))
                    continue
                }
                let lineType = allowed.contains(line.type) ? line.type : .paragraph
                let block = add(lineType, line.text, indent: line.indent, isChecked: line.isChecked)
                if !line.rich.isEmpty { repository.setText(block, line.text, rich: line.rich) }
                if lineType == .code, let language = line.language { repository.setCodeLanguage(block, language) }
                created.append(block)
                // The spec's own extras (a due day, a toggle's answer) go to its first block of
                // its own type.
                if specBlock == nil, lineType == type { specBlock = block }
            }
            if type == .todo, let block = specBlock, let due = spec["due"]?.stringValue.flatMap(DueDay.init(string:)) {
                repository.setDue(block, due)
            }
            if type == .toggle, let block = specBlock, let answer = spec["answer"]?.stringValue, !answer.isEmpty {
                for piece in PictureLines.pieces(answer) {
                    guard case .words(let words) = piece else {
                        if case .picture(let one) = piece, let data = picture(.string(one.source)) { addPicture(data, one.words, indent: 1) }
                        continue
                    }
                    for line in MarkdownBlocks.lines(words).prefix(50) where line.type != .table {
                        let lineType = allowed.contains(line.type) && line.type != .toggle ? line.type : .paragraph
                        let child = add(lineType, line.text, indent: 1 + line.indent, isChecked: line.isChecked)
                        if !line.rich.isEmpty { repository.setText(child, line.text, rich: line.rich) }
                        created.append(child)
                    }
                }
                repository.setCollapsed(block, true)
            }
        }
        return created
    }

    /// Where written blocks go: at the end of the page, or right after a block (`nil`: at the top).
    enum Position {
        case end
        case after(Block?)
    }

    /// Accepts the stored forms (`weekly-2`) and the plain words the model is told to use.
    static func repeatRule(_ text: String) -> RepeatRule? {
        switch text.lowercased() {
        case "weekly": .weekly(weekday: 1)
        case "monthly": .monthly(day: 1)
        default: RepeatRule(string: text.lowercased())
        }
    }

    /// Code without the ``` fences a model may put round it.
    static func unfenced(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        guard let first = lines.first?.trimmingCharacters(in: .whitespaces), first.hasPrefix("```") else { return text }
        lines.removeFirst()
        if let last = lines.last?.trimmingCharacters(in: .whitespaces), last == "```" { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    /// The language named on a ``` fence, if the text has one.
    static func fenceLanguage(_ text: String) -> CodeLanguage? {
        guard let first = text.components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespaces), first.hasPrefix("```") else { return nil }
        return CodeLanguage(fence: String(first.dropFirst(3)).trimmingCharacters(in: .whitespaces))
    }

    /// Lowercased without accents, for matching "Krebs" with "krebs" and "examen" with "exámen".
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }
}

/// The pages one answer of Jot edits, as they were before its first edit of each: all its
/// edits of a page make one card, with one Undo.
@MainActor
public final class EditSession {
    var baselines: [UUID: [PageSnapshot.Item]] = [:]
    var changeIDs: [UUID: UUID] = [:]
    /// What this answer changed in each database, by the database's page.
    var databases: [UUID: DatabaseEdit] = [:]
    /// What this answer wrote over in each spreadsheet, by its block, and its card.
    var sheets: [UUID: (card: UUID, before: ChangeMemory.SheetBefore)] = [:]

    public init() {}

    /// After an Undo, the next edit of the page starts a new card.
    public func forget(_ page: UUID) {
        baselines[page] = nil
        changeIDs[page] = nil
        databases[page] = nil
    }
}
