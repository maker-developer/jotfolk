import Foundation
import JotfolkCore
import SwiftData

// Putting pages in order by hand, several at once, and taking it back.

/// Where a page was and how it looked, to go back to it.
public struct PlaceMemory: Sendable {
    public var id: UUID
    var parent: UUID?
    var sortKey: String
    var title: String
    var icon: String?
    var isFavorite: Bool
    var isTrashed: Bool
    var updatedAt: Date
}

extension PageRepository {
    /// The pages that aren't under another of them: moving those moves them all.
    public func topmost(_ pages: [Page]) -> [Page] {
        pages.filter { page in !pages.contains { $0.uuid != page.uuid && $0.contains(page) } }
    }

    /// Puts pages in a place, together and in this order, before one of what's there (`nil` is at
    /// the end). Being put somewhere isn't being edited, so their dates stay.
    ///
    /// - Returns: the keys of others it had to change to make room, to put back with `putBack(keys:)`.
    @discardableResult
    public func place(_ pages: [Page], in parent: Page?, before next: Page? = nil) throws -> [UUID: String] {
        let moving = topmost(pages)
        if let parent, moving.contains(where: { $0.contains(parent) }) { throw RepositoryError.cycle }
        let ids = Set(moving.map(\.uuid))
        var rest = (parent?.visibleChildren ?? rootPages()).filter { !ids.contains($0.uuid) }
        let index = next.flatMap { next in rest.firstIndex { $0.uuid == next.uuid } } ?? rest.count
        let lower = index > 0 ? rest[index - 1].sortKey : nil, upper = index < rest.count ? rest[index].sortKey : nil
        for page in moving where page.parent?.uuid != parent?.uuid { page.parent = parent }
        if let keys = try? FractionalIndex.keys(count: moving.count, between: lower, and: upper) {
            for (page, key) in zip(moving, keys) { page.sortKey = key }
            return [:]
        }
        let old = Dictionary(uniqueKeysWithValues: rest.map { ($0.uuid, $0.sortKey) })
        rest.insert(contentsOf: moving, at: index)
        for (page, key) in zip(rest, (try? FractionalIndex.keys(count: rest.count)) ?? []) { page.sortKey = key }
        return old
    }

    public func putBack(keys: [UUID: String]) {
        for (id, key) in keys { page(with: id)?.sortKey = key }
    }

    public func remember(_ pages: [Page]) -> [PlaceMemory] {
        pages.map {
            PlaceMemory(id: $0.uuid, parent: $0.parent?.uuid, sortKey: $0.sortKey, title: $0.title, icon: $0.icon,
                        isFavorite: $0.isFavorite, isTrashed: $0.trashedAt != nil, updatedAt: $0.updatedAt)
        }
    }

    /// Puts pages back where they were and as they were. One that's gone for good is left out; one
    /// whose place is gone goes to the top level.
    public func putBack(_ memories: [PlaceMemory]) {
        for memory in memories {
            guard let page = page(with: memory.id) else { continue }
            if page.trashedAt != nil, !memory.isTrashed { restore(page) }
            if page.parent?.uuid != memory.parent {
                let parent = memory.parent.flatMap(self.page(with:))
                if let parent, parent.trashedAt == nil, !page.contains(parent) { page.parent = parent } else { page.parent = nil }
            }
            if page.sortKey != memory.sortKey { page.sortKey = memory.sortKey }
            if page.title != memory.title { page.title = memory.title }
            if page.icon != memory.icon { page.icon = memory.icon }
            if page.isFavorite != memory.isFavorite { page.isFavorite = memory.isFavorite }
            if page.updatedAt != memory.updatedAt { page.updatedAt = memory.updatedAt }
        }
    }
}
