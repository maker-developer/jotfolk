import Foundation
import SwiftData
import JotfolkCore

public enum RepositoryError: Error, Equatable {
    /// A page cannot be moved inside itself or one of its descendants.
    case cycle
}

/// All writes to pages go through here, so the rules (ordering keys, timestamps, trash,
/// search text) live in one place.
@MainActor
public struct PageRepository {
    public let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Queries

    public func page(with uuid: UUID) -> Page? {
        var descriptor = FetchDescriptor<Page>(predicate: #Predicate { $0.uuid == uuid })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Top-level pages that are not in the trash, in sidebar order. Database rows are excluded.
    public func rootPages() -> [Page] {
        let descriptor = FetchDescriptor<Page>(predicate: #Predicate { $0.parent == nil && $0.trashedAt == nil })
        let pages = (try? context.fetch(descriptor)) ?? []
        return pages.filter { $0.kind != .row }.sorted(by: Page.siblingOrder)
    }

    /// Every page outside the trash (database rows excluded).
    public func livePages() -> [Page] {
        let descriptor = FetchDescriptor<Page>(predicate: #Predicate { $0.trashedAt == nil })
        return ((try? context.fetch(descriptor)) ?? []).filter { $0.kind != .row }
    }

    /// Pages moved to the trash directly (not those that went with a trashed ancestor), newest first.
    public func trashedRoots() -> [Page] {
        let descriptor = FetchDescriptor<Page>(predicate: #Predicate { $0.trashedAt != nil })
        let pages = (try? context.fetch(descriptor)) ?? []
        return pages
            .filter { $0.parent == nil || $0.parent?.trashedAt == nil }
            .sorted { ($0.trashedAt ?? .distantPast) > ($1.trashedAt ?? .distantPast) }
    }

    // MARK: - Creating

    /// Creates a page at the end of `parent`'s children (or of the top level).
    @discardableResult
    public func createPage(
        title: String = "",
        icon: String? = nil,
        parent: Page? = nil,
        kind: PageKind = .document,
        uuid: UUID = UUID()
    ) -> Page {
        let siblings = parent?.visibleChildren ?? rootPages()
        let page = Page(uuid: uuid, title: title, icon: icon, kind: kind, sortKey: FractionalIndex.key(after: siblings.last?.sortKey))
        context.insert(page)
        page.parent = parent
        return page
    }

    /// Appends a block at the end of a page.
    @discardableResult
    public func appendBlock(
        to page: Page,
        type: BlockType = .paragraph,
        text: String = "",
        indent: Int = 0,
        isChecked: Bool = false
    ) -> Block {
        let block = Block(type: type, plainText: text, sortKey: FractionalIndex.key(after: page.orderedBlocks.last?.sortKey), indent: indent)
        block.isChecked = isChecked
        context.insert(block)
        block.page = page
        refreshPlainText(of: page)
        return block
    }

    // MARK: - Editing

    public func rename(_ page: Page, to title: String) {
        guard page.title != title else { return }
        page.title = title
        page.updatedAt = .now
    }

    public func setIcon(_ page: Page, to icon: String?) {
        page.icon = icon
        page.updatedAt = .now
    }

    public func setFavorite(_ page: Page, _ isFavorite: Bool) {
        page.isFavorite = isFavorite
    }

    /// Rebuilds the page's search text from its blocks.
    public func refreshPlainText(of page: Page) {
        page.plainTextCache = page.orderedBlocks
            .map(\.plainText)
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        page.updatedAt = .now
    }

    // MARK: - Moving

    /// Moves `page` under `newParent` (`nil` = top level), at `index` among its new siblings
    /// (`nil` = at the end).
    public func move(_ page: Page, to newParent: Page?, at index: Int? = nil) throws {
        if let newParent, page.contains(newParent) {
            throw RepositoryError.cycle
        }
        let siblings = (newParent?.visibleChildren ?? rootPages()).filter { $0.uuid != page.uuid }
        let position = min(max(index ?? siblings.count, 0), siblings.count)
        page.sortKey = key(at: position, in: siblings)
        page.parent = newParent
        page.updatedAt = .now
    }

    /// Reorders siblings with the semantics of SwiftUI's `onMove(perform:)`. Only the moved
    /// pages get new keys, unless the neighbors' keys collide and the list must be renumbered.
    public func reorder(_ siblings: [Page], fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.sorted().map { siblings[$0] }
        guard !moving.isEmpty else { return }
        var remaining = siblings.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let insertAt = destination - source.filter { $0 < destination }.count
        let lower = insertAt > 0 ? remaining[insertAt - 1].sortKey : nil
        let upper = insertAt < remaining.count ? remaining[insertAt].sortKey : nil
        if let keys = try? FractionalIndex.keys(count: moving.count, between: lower, and: upper) {
            for (page, key) in zip(moving, keys) {
                page.sortKey = key
            }
        } else {
            remaining.insert(contentsOf: moving, at: insertAt)
            renumber(remaining)
        }
    }

    // MARK: - Trash

    /// Moves a page and its subpages to the trash.
    public func trash(_ page: Page) {
        let now = Date.now
        forEachInSubtree(of: page) { node in
            if node.trashedAt == nil { node.trashedAt = now }
        }
    }

    /// Restores a page and the subpages that went to the trash with it. If its parent is still
    /// in the trash, the page moves to the top level.
    public func restore(_ page: Page) {
        guard let trashedAt = page.trashedAt else { return }
        forEachInSubtree(of: page) { node in
            if node.trashedAt == trashedAt { node.trashedAt = nil }
        }
        if let parent = page.parent, parent.trashedAt != nil {
            let roots = rootPages().filter { $0.uuid != page.uuid }
            page.parent = nil
            page.sortKey = FractionalIndex.key(after: roots.last?.sortKey)
        }
        page.updatedAt = .now
    }

    /// Deletes a page, its subpages and its content for good.
    public func deletePermanently(_ page: Page) {
        purge([page])
    }

    // MARK: - Blank pages

    /// A page nobody put anything in: no title, icon, cover or subpages, and at most one empty
    /// line. A "New Page" opened by mistake, and left, is removed (see `removeIfBlank`), so
    /// blank pages don't pile up.
    public func isBlank(_ page: Page) -> Bool {
        // A new database at the top level nobody named, filled or changed.
        if page.kind == .database, page.trashedAt == nil, page.parent == nil, !page.isFavorite, page.title.isEmpty,
           let database = page.database { return isUntouched(database) }
        guard page.kind == .document, page.trashedAt == nil, !page.isTemplate, !page.isFavorite,
              page.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              page.coverAssetUUID == nil, page.database == nil,
              (page.children ?? []).isEmpty
        else { return false }
        let blocks = page.blocks ?? []
        // A new spreadsheet comes with its icon, and is as blank while nothing is written in it.
        if blocks.count == 1, blocks[0].type == .sheet {
            return blocks[0].plainText.isEmpty && blocks[0].workbook.sheets.allSatisfy { $0.cells.isEmpty && $0.charts.isEmpty }
        }
        // A new document or presentation, with nothing written yet.
        if page.icon == Self.paperIcon, page.paperBlock != nil {
            return blocks.allSatisfy { $0.type == .paper || ($0.type.hasText && $0.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
        }
        if page.icon == Self.deckIcon, page.deckBlock != nil {
            let slides = blocks.filter { $0.type == .slide }
            return slides.count <= 1 && slides.allSatisfy { $0.slide.items.allSatisfy(\.isEmpty) && $0.slide.notes.isEmpty && ($0.canvas?.drawing.isEmpty ?? true) }
        }
        // Or a meeting nobody recorded.
        if page.icon == Self.meetingIcon, let block = page.meetingBlock, block.meeting.isNew, block.asset == nil {
            return blocks.allSatisfy { $0.type == .meeting || ($0.type == .paragraph && $0.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
        }
        // And so is a new drawing with nothing on it.
        if page.icon == "pen-nib", blocks.count == 1, blocks[0].type == .canvas, let canvas = blocks[0].canvas {
            return canvas.drawing.isEmpty && blocks[0].board.items.isEmpty
        }
        // Or a new list with nothing in it.
        if page.icon == "list-todo" { return blocks.allSatisfy { $0.type == .todo && $0.checklistItem.isBlank } }
        guard page.icon == nil else { return false }
        return blocks.count <= 1 && blocks.allSatisfy {
            $0.type == .paragraph && $0.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// Deletes `page` for good if it's blank, with any link to it in another page (a subpage
    /// made with /page and left empty). Answers whether it did.
    @discardableResult
    public func removeIfBlank(_ page: Page) -> Bool {
        guard page.modelContext != nil, !page.isDeleted, isBlank(page) else { return false }
        let id = page.uuid
        let descriptor = FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == "pageLink" })
        for block in (try? context.fetch(descriptor)) ?? [] where block.linkedPageID == id {
            let host = block.page
            block.page = nil
            context.delete(block)
            if let host { host.updatedAt = .now }
        }
        context.delete(page)
        return true
    }

    /// Removes blank pages made before `date` (left by an earlier launch).
    public func removeBlankPages(createdBefore date: Date) {
        let descriptor = FetchDescriptor<Page>(predicate: #Predicate { $0.trashedAt == nil && $0.title == "" })
        for page in (try? context.fetch(descriptor)) ?? [] where page.createdAt < date {
            removeIfBlank(page)
        }
    }

    /// Deletes everything in the trash.
    public func emptyTrash() {
        purge(trashedRoots())
    }

    /// Deletes pages that have been in the trash for more than `days` days.
    public func purgeTrash(olderThan days: Int, now: Date = .now) {
        let cutoff = now.addingTimeInterval(-Double(days) * 24 * 60 * 60)
        purge(trashedRoots().filter { ($0.trashedAt ?? now) < cutoff })
    }

    /// Deletes pages for good, with their subpages and blocks, outside undo.
    ///
    /// Deleting for good can't be undone anyway, and leaving it to undo crashes SwiftData: the
    /// cascade removes subpages and blocks undo never took a snapshot of, and the undo group's
    /// checkpoint then fails ("A snapshot should exist before creating a new snapshot for
    /// undo"). So undo is off the context while each page goes, deepest first with its blocks,
    /// and the change is saved at once.
    private func purge(_ roots: [Page]) {
        guard !roots.isEmpty else { return }
        // What is pending (moving these pages to the trash, say) is saved first, then undo is
        // taken off the context while the pages go, and given back, empty, after.
        try? context.save()
        let undo = context.undoManager
        undo?.removeAllActions()
        context.undoManager = nil
        defer {
            context.undoManager = undo
        }
        var pages: [Page] = []
        for root in roots { forEachInSubtree(of: root) { pages.append($0) } }
        for page in pages.reversed() where !page.isDeleted {
            for block in page.blocks ?? [] where !block.isDeleted {
                context.delete(block)
            }
            context.delete(page)
        }
        try? context.save()
    }

    // MARK: - Helpers

    private func forEachInSubtree(of page: Page, _ body: (Page) -> Void) {
        body(page)
        for child in page.children ?? [] {
            forEachInSubtree(of: child, body)
        }
    }

    /// A key for inserting at `position` in `siblings` (which must be in order).
    private func key(at position: Int, in siblings: [Page]) -> String {
        let lower = position > 0 ? siblings[position - 1].sortKey : nil
        let upper = position < siblings.count ? siblings[position].sortKey : nil
        if let key = try? FractionalIndex.key(between: lower, and: upper) {
            return key
        }
        // Neighbor keys collide (e.g. created at the same time on two devices): renumber and retry.
        renumber(siblings)
        let newLower = position > 0 ? siblings[position - 1].sortKey : nil
        let newUpper = position < siblings.count ? siblings[position].sortKey : nil
        return (try? FractionalIndex.key(between: newLower, and: newUpper)) ?? FractionalIndex.key(after: newLower)
    }

    /// Gives `pages` fresh, evenly growing keys in their current array order.
    private func renumber(_ pages: [Page]) {
        guard let keys = try? FractionalIndex.keys(count: pages.count) else { return }
        for (page, key) in zip(pages, keys) {
            page.sortKey = key
        }
    }
}
