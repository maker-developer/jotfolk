import Foundation
import SwiftData
import JotfolkCore

// Versions of a page: taking a snapshot of it, and putting one back.

/// A block that's been deleted comes back as a new one. This remembers which one each became, so what was
/// done to it before can still be undone once what came later has been.
@MainActor
enum BlockHeirs {
    private static var next: [UUID: UUID] = [:]

    static func now(_ id: UUID) -> UUID {
        var id = id
        while let heir = next[id] { id = heir }
        return id
    }

    /// - Parameter heir: a block just made: never one that has left its place to another.
    static func leave(_ id: UUID, to heir: UUID) { next[now(id)] = heir }
}

extension PageRepository {
    /// The page as it is now.
    public func snapshot(of page: Page, date: Date = .now) -> PageSnapshot {
        let items = page.orderedBlocks.map { block in
            PageSnapshot.Item(
                id: block.uuid,
                type: block.typeRaw,
                text: block.plainText,
                rich: block.richText,
                indent: block.indent,
                checked: block.isChecked,
                collapsed: block.isCollapsed,
                payload: block.payload,
                drawing: block.canvas?.drawing,
                canvasHeight: block.canvas?.height,
                paper: block.canvas?.paperRaw,
                asset: block.asset?.uuid,
                pictures: block.canvas?.thumbnail
            )
        }
        return PageSnapshot(date: date, title: page.title, icon: page.icon, items: items)
    }

    /// Puts a page back the way a snapshot has it. Blocks still on the page are changed in
    /// place (so other devices see an edit, not a new block); those missing come back as new
    /// blocks, and those added since go away. A photo or PDF whose file is gone stays out.
    public func restore(_ snapshot: PageSnapshot, to page: Page) {
        rename(page, to: snapshot.title)
        if page.icon != snapshot.icon { setIcon(page, to: snapshot.icon) }
        var existing: [UUID: Block] = [:]
        for block in page.orderedBlocks { existing[block.uuid] = block }
        let keys = (try? FractionalIndex.keys(count: snapshot.items.count)) ?? []
        var kept: Set<UUID> = []
        for (index, item) in snapshot.items.enumerated() {
            let type = BlockType(rawValue: item.type) ?? .paragraph
            if [.image, .pdf, .file, .audio, .meeting].contains(type), let id = item.asset, asset(with: id) == nil {
                continue
            }
            let block: Block
            if let found = existing[item.id] ?? existing[BlockHeirs.now(item.id)], !kept.contains(found.uuid) {
                block = found
            } else {
                block = Block(type: type)
                context.insert(block)
                block.page = page
                BlockHeirs.leave(item.id, to: block.uuid)
            }
            kept.insert(block.uuid)
            if index < keys.count { block.sortKey = keys[index] }
            apply(item, to: block)
        }
        for block in page.orderedBlocks where !kept.contains(block.uuid) {
            deleteBlock(block)
        }
        refreshPlainText(of: page)
    }

    /// Gives a block a snapshot's content (not its place).
    func apply(_ item: PageSnapshot.Item, to block: Block) {
        block.typeRaw = item.type
        block.plainText = item.text
        block.richText = item.rich
        block.indent = item.indent
        block.isChecked = item.checked
        block.isCollapsed = item.collapsed
        block.payload = item.payload
        if let drawing = item.drawing {
            let canvas = block.canvas ?? {
                let canvas = PageCanvas()
                context.insert(canvas)
                block.canvas = canvas
                return canvas
            }()
            if canvas.drawing != drawing {
                canvas.drawing = drawing
                canvas.recognizedText = ""
            }
            if let height = item.canvasHeight { canvas.height = height }
            if let paper = item.paper { canvas.paperRaw = paper }
            // Photos added since stay: other versions may still show them.
            if let pictures = item.pictures, canvas.thumbnail != pictures {
                let old = PageCanvas()
                old.thumbnail = pictures
                canvas.pictures = canvas.pictures.merging(old.pictures) { mine, _ in mine }
            }
            canvas.updatedAt = .now
        }
        if let id = item.asset, block.asset?.uuid != id {
            block.asset = asset(with: id)
        }
        block.updatedAt = .now
    }

    /// Puts back what an assistant's edit changed: the blocks it removed come back where they
    /// were, those it changed get their words back, those it added go, and those it moved
    /// return to their place. Changes made since to other blocks stay.
    public func revert(_ edit: PageEdit, in page: Page) {
        let added = Set(edit.added).union(edit.added.map(BlockHeirs.now))
        for block in page.orderedBlocks where added.contains(block.uuid) {
            deleteBlock(block)
        }
        let before = Dictionary(edit.before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var current = Dictionary(page.orderedBlocks.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
        var previous: Block?
        for id in edit.order {
            var block = current[id] ?? current[BlockHeirs.now(id)]
            if let item = before[id] {
                if block == nil {
                    let type = BlockType(rawValue: item.type) ?? .paragraph
                    if [.image, .pdf, .file, .audio, .meeting].contains(type), let asset = item.asset, self.asset(with: asset) == nil { continue }
                    let made = insertBlock(in: page, after: previous, type: type)
                    BlockHeirs.leave(id, to: made.uuid)
                    current[id] = made
                    block = made
                }
                if let block { apply(item, to: block) }
            }
            guard let block else { continue }
            let blocks = page.orderedBlocks
            let index = blocks.firstIndex { $0.uuid == block.uuid }
            let previousIndex = previous.flatMap { previous in blocks.firstIndex { $0.uuid == previous.uuid } }
            if let index, index <= (previousIndex ?? -1) {
                place(block, after: previous)
            }
            previous = block
        }
        refreshPlainText(of: page)
    }

    /// Moves a block to right after another one (`nil`: to the top).
    public func place(_ block: Block, after previous: Block?) {
        guard let page = block.page else { return }
        let blocks = page.orderedBlocks.filter { $0.uuid != block.uuid }
        let lower = previous?.sortKey
        let upper: String?
        if let previous, let index = blocks.firstIndex(where: { $0.uuid == previous.uuid }) {
            upper = index + 1 < blocks.count ? blocks[index + 1].sortKey : nil
        } else {
            upper = blocks.first?.sortKey
        }
        if let key = try? FractionalIndex.key(between: lower, and: upper) {
            block.sortKey = key
        } else {
            var ordered = blocks
            let at = previous.flatMap { previous in ordered.firstIndex { $0.uuid == previous.uuid } }.map { $0 + 1 } ?? 0
            ordered.insert(block, at: at)
            let keys = (try? FractionalIndex.keys(count: ordered.count)) ?? []
            for (block, key) in zip(ordered, keys) { block.sortKey = key }
        }
        block.updatedAt = .now
        page.updatedAt = .now
    }

    private func asset(with uuid: UUID) -> Asset? {
        var descriptor = FetchDescriptor<Asset>(predicate: #Predicate { $0.uuid == uuid })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}
