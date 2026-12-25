import Foundation
import SwiftData
import JotfolkCore

// What the assistant really did, as the app counts it in the notes, not as the model remembers
// it: the record a job's last words are told to go by, and the line under an answer that made
// several things. A database's rows, a page's blocks and a file's folder are read from the store
// when the record is made, so a claim like "the database has one row" can't stand against it.

/// The work of an answer or a job, counted from the pages themselves.
public struct AssistantRecord: Equatable, Sendable {
    public struct Database: Equatable, Sendable {
        public var title: String
        public var rows: Int
        public var isNew: Bool
    }

    public struct Task: Equatable, Sendable {
        public var text: String
        public var page: String
        public var due: DueDay?
        public var reminder: ReminderTime?
        public var repeatRule: String?
        public var priority: TaskPriority?
        public var isNew: Bool
    }

    public struct Document: Equatable, Sendable {
        public var title: String
        /// Where it is, as a path of titles, so a page in the wrong place shows.
        public var place: String
        public var blocks: Int
        public var isEmpty: Bool
        public var isNew: Bool
        /// A file of a code project, by its name (index.html), rather than a page.
        public var isFile: Bool
    }

    public var databases: [Database] = []
    public var tasks: [Task] = []
    public var documents: [Document] = []
    /// Pages moved to the Trash.
    public var trashed: [String] = []
    /// Folders made and pages arranged, a line each for the model.
    public var arranged: [String] = []

    public var isEmpty: Bool { databases.isEmpty && tasks.isEmpty && documents.isEmpty && trashed.isEmpty && arranged.isEmpty }

    public var newPages: Int { documents.filter { $0.isNew && !$0.isFile }.count }
    public var newFiles: Int { documents.filter { $0.isNew && $0.isFile }.count }
    public var changedPages: Int { documents.filter { !$0.isNew && !$0.isFile }.count }
    public var changedFiles: Int { documents.filter { !$0.isNew && $0.isFile }.count }
    public var newTasks: Int { tasks.filter(\.isNew).count }

    /// For the model: one line per thing, exact titles, real counts.
    public var lines: [String] {
        var lines: [String] = []
        for database in databases {
            lines.append("Database “\(database.title)” (\(database.isNew ? "created" : "changed")): \(database.rows) row\(database.rows == 1 ? "" : "s") now.")
        }
        for task in tasks {
            var parts = ["To-do “\(task.text)” in “\(task.page)” (\(task.isNew ? "created" : "changed"))"]
            if let due = task.due { parts.append("due \(due.string)") } else { parts.append("no due day") }
            if let reminder = task.reminder { parts.append("reminder \(reminder.string)") }
            if let rule = task.repeatRule { parts.append("repeats \(rule)") }
            if let priority = task.priority { parts.append("\(priority.rawValue) priority") }
            lines.append(parts.joined(separator: ", ") + ".")
        }
        for document in documents {
            let what = document.isFile ? "File" : "Page"
            let state = document.isNew ? "created" : "changed"
            let size = document.isEmpty ? "empty" : "\(document.blocks) block\(document.blocks == 1 ? "" : "s")"
            lines.append("\(what) “\(document.title)” in “\(document.place)” (\(state)): \(size).")
        }
        for title in trashed {
            lines.append("Page “\(title)” moved to the Trash.")
        }
        return lines + arranged
    }
}

extension AssistantTools {
    /// The record of these changes (the ones not undone), read from the store now.
    public func record(of changes: [AssistantChange]) -> AssistantRecord {
        var record = AssistantRecord()
        var databases: [UUID: AssistantRecord.Database] = [:]
        var databaseOrder: [UUID] = []
        var documents: [UUID: AssistantRecord.Document] = [:]
        var documentOrder: [UUID] = []
        var tasks: [UUID: AssistantRecord.Task] = [:]
        var taskOrder: [UUID] = []

        func noteDatabase(_ page: Page, isNew: Bool) {
            let rows = page.database?.liveRows.count ?? 0
            if var known = databases[page.uuid] {
                known.rows = rows
                known.isNew = known.isNew || isNew
                databases[page.uuid] = known
            } else {
                databases[page.uuid] = .init(title: page.title, rows: rows, isNew: isNew)
                databaseOrder.append(page.uuid)
            }
        }
        func noteDocument(_ page: Page, isNew: Bool) {
            let isFile = repository.fileType(of: page) != nil
            let entry = AssistantRecord.Document(
                title: page.title.isEmpty ? "Untitled" : page.title,
                place: page.ancestors.isEmpty ? "top level" : page.ancestors.map { $0.title.isEmpty ? "Untitled" : $0.title }.joined(separator: " › "),
                blocks: (page.blocks ?? []).count,
                isEmpty: repository.hasNoContent(page) && page.visibleChildren.isEmpty,
                isNew: isNew || (documents[page.uuid]?.isNew ?? false),
                isFile: isFile
            )
            if documents[page.uuid] == nil { documentOrder.append(page.uuid) }
            documents[page.uuid] = entry
        }
        func noteTask(_ block: Block, isNew: Bool) {
            let entry = AssistantRecord.Task(
                text: block.plainText,
                page: block.page?.title ?? "",
                due: block.dueDay,
                reminder: block.reminderTime,
                repeatRule: block.repeatRule?.string,
                priority: block.priority,
                isNew: isNew || (tasks[block.uuid]?.isNew ?? false)
            )
            if tasks[block.uuid] == nil { taskOrder.append(block.uuid) }
            tasks[block.uuid] = entry
        }
        func livePage(_ id: UUID) -> Page? {
            guard let page = repository.page(with: id), !page.isTrashed else { return nil }
            return page
        }

        for change in changes {
            switch change.kind {
            case .createdPage:
                // A new page, database or file; a to-do's new weekly page is left to the to-do.
                guard let page = livePage(change.pageID) else { continue }
                if page.kind == .database { noteDatabase(page, isNew: true) } else { noteDocument(page, isNew: true) }
            case .editedDatabase:
                if let page = livePage(change.pageID) { noteDatabase(page, isNew: false) }
            case .addedBlocks, .editedPage, .renamedPage, .movedPage:
                guard let page = livePage(change.pageID) else { continue }
                if page.kind == .database { noteDatabase(page, isNew: false) } else { noteDocument(page, isNew: false) }
            case .addedTask:
                let block = change.createdBlockIDs.first.flatMap(liveBlock)
                    ?? livePage(change.pageID).flatMap { page in
                        page.orderedBlocks.last { $0.type == .todo && $0.plainText == change.detail }
                    }
                if let block { noteTask(block, isNew: true) }
            case .updatedTask:
                if let block = change.blockID.flatMap(liveBlock) { noteTask(block, isNew: false) }
            case .trashedPage:
                record.trashed.append(change.otherPageIDs.isEmpty ? change.pageTitle : change.detail)
            case .plannedTasks:
                for task in change.memory?.tasks ?? [] {
                    if let block = liveBlock(task.id) { noteTask(block, isNew: false) }
                }
            case .editedSheet:
                if let page = livePage(change.pageID) { noteDocument(page, isNew: false) }
            case .arrangedPages:
                guard let page = livePage(change.pageID) else { continue }
                switch change.memory?.action {
                case .duplicate: noteDocument(page, isNew: true)
                case .view, .newView: noteDatabase(page, isNew: false)
                default: if let line = arrangedLine(change, page: page) { record.arranged.append(line) }
                }
            }
        }
        record.databases = databaseOrder.compactMap { databases[$0] }
        record.documents = documentOrder.compactMap { documents[$0] }
        record.tasks = taskOrder.compactMap { tasks[$0] }
        return record
    }

    /// What was arranged, as the page is now.
    private func arrangedLine(_ change: AssistantChange, page: Page) -> String? {
        let title = "“\(page.title.isEmpty ? "Untitled" : page.title)”"
        switch change.memory?.action {
        case .folder:
            let count = page.visibleChildren.count
            return "Folder \(title) (created): \(count) page\(count == 1 ? "" : "s") in it now."
        case .look: return "The look of \(title) (changed)."
        case .favorite, .unfavorite: return "\(title) is \(page.isFavorite ? "" : "not ")a favorite."
        case .order: return "\(title) moved to another place in “\(page.parent?.title ?? "the top level")”."
        case .restore: return "\(title) is back from the Trash."
        case .merged: return "\(change.detail) pages joined into \(title)."
        case .split: return "\(title) split into \(change.detail) pages inside it."
        case .replaced: return "“\(change.pageTitle)” in \(change.detail) pages."
        case .version: return "\(title) is back as it was."
        default: return nil
        }
    }

    private func liveBlock(_ uuid: UUID) -> Block? {
        var descriptor = FetchDescriptor<Block>(predicate: #Predicate { $0.uuid == uuid })
        descriptor.fetchLimit = 1
        guard let block = try? repository.context.fetch(descriptor).first, let page = block.page, !page.isTrashed else { return nil }
        return block
    }
}
