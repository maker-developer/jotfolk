import Foundation
import SwiftData
import JotfolkCore

extension PageRepository {
    /// Everything that ties one page to another: links, tasks about a page, tables shown in another
    /// page and the relations of databases. A row's go to its database. What's already said by one
    /// being inside the other is left out, and so is saying the same thing twice.
    public func connections() -> [PageConnection] {
        let link = BlockType.pageLink.rawValue, embed = BlockType.databaseEmbed.rawValue, todo = BlockType.todo.rawValue
        let blocks = (try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.typeRaw == link || $0.typeRaw == embed || $0.typeRaw == todo }))) ?? []
        var live: [UUID: Page] = [:]
        for page in (try? context.fetch(FetchDescriptor<Page>(predicate: #Predicate { $0.trashedAt == nil }))) ?? [] where !page.isTemplate { live[page.uuid] = page }
        /// The page itself, or the database a row is in.
        func whole(_ id: UUID?) -> Page? {
            guard let page = id.flatMap({ live[$0] }) else { return nil }
            guard page.kind == .row else { return page }
            return page.rowOf?.hostPage.flatMap { live[$0.uuid] }
        }
        var found: [PageConnection] = [], seen: Set<PageConnection> = []
        func add(_ one: Page?, _ other: Page?, _ kind: PageConnection.Kind) {
            guard let one, let other, one.uuid != other.uuid, one.parent?.uuid != other.uuid, other.parent?.uuid != one.uuid else { return }
            // There and back is one tie.
            guard !seen.contains(PageConnection(from: other.uuid, to: one.uuid, kind: kind)), seen.insert(PageConnection(from: one.uuid, to: other.uuid, kind: kind)).inserted else { return }
            found.append(PageConnection(from: one.uuid, to: other.uuid, kind: kind))
        }
        for block in blocks {
            guard !block.payload.isEmpty, let target = block.linkedPageID else { continue }
            add(whole(block.page?.uuid), whole(target), block.typeRaw == link ? .link : block.typeRaw == embed ? .table : .task)
        }
        for page in live.values.sorted(by: { ($0.createdAt, $0.uuid.uuidString) < ($1.createdAt, $1.uuid.uuidString) }) where page.kind == .database {
            for property in page.database?.properties ?? [] where property.type == .relation {
                add(page, whole(property.settings.relationTarget), .relation(property.name))
            }
        }
        return found.sorted { ($0.from.uuidString, $0.to.uuidString) < ($1.from.uuidString, $1.to.uuidString) }
    }

    /// Ties two pages with a link, written at the end of the one that can hold it; nil when neither
    /// can (two databases) or they're tied already.
    @discardableResult
    public func connect(_ one: Page, _ other: Page) -> Block? {
        guard one.uuid != other.uuid else { return nil }
        // Written where it's read: a page before a folder, and never in a database.
        let holders = [(one, other), (other, one)].filter { $0.0.kind == .document }
        guard let (page, target) = holders.first(where: { !PageMark($0.0.icon).isFolder }) ?? holders.first else { return nil }
        let isThere = { (page: Page, id: UUID) in (page.blocks ?? []).contains { $0.type == .pageLink && $0.linkedPageID == id } }
        guard !isThere(page, target.uuid), !isThere(target, page.uuid) else { return nil }
        // Over the empty line one writes on, when there is one.
        let last = page.orderedBlocks.last, isEmpty = last.map { $0.type == .paragraph && $0.plainText.isEmpty } ?? false
        return insertPageLink(in: page, after: isEmpty ? page.orderedBlocks.dropLast().last : last, to: target)
    }
}
