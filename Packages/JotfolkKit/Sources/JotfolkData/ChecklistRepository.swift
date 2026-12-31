import Foundation
import SwiftData
import JotfolkCore

// What a list does to its page's blocks, several at a time.

extension Block {
    /// This block as a list sees it.
    public var checklistItem: Checklist.Item {
        Checklist.Item(id: uuid, type: type, indent: indent, isDone: isChecked, text: plainText, due: dueDay, time: reminderTime, priority: priority)
    }
}

extension PageRepository {
    /// Blocks as they were, to bring back once deleted: as new ones, in their old place.
    public struct BlockMemory {
        let type: String, key: String, indent: Int, rich: Data, text: String, isChecked: Bool, payload: Data, createdAt: Date
    }

    public func remember(blocks: [Block]) -> [BlockMemory] {
        blocks.map {
            BlockMemory(type: $0.typeRaw, key: $0.sortKey, indent: $0.indent, rich: $0.richText, text: $0.plainText,
                        isChecked: $0.isChecked, payload: $0.payload, createdAt: $0.createdAt)
        }
    }

    public func bringBack(_ memories: [BlockMemory], to page: Page) {
        for memory in memories {
            let block = Block(type: BlockType(rawValue: memory.type) ?? .todo, plainText: memory.text, sortKey: memory.key, indent: memory.indent)
            block.richText = memory.rich
            block.isChecked = memory.isChecked
            block.payload = memory.payload
            block.createdAt = memory.createdAt
            context.insert(block)
            block.page = page
        }
        refreshPlainText(of: page)
    }

    public func delete(_ blocks: [Block], from page: Page) {
        for block in blocks {
            block.page = nil
            context.delete(block)
        }
        refreshPlainText(of: page)
    }

    /// Ticks or unticks several at once. Ones that come back by themselves aren't left ticked.
    public func setChecked(_ blocks: [Block], _ isChecked: Bool, in page: Page) {
        for block in blocks where block.isChecked != isChecked {
            block.isChecked = isChecked
            block.updatedAt = .now
        }
        refreshPlainText(of: page)
    }

    public func move(_ move: Checklist.Move, in page: Page) {
        let blocks = page.orderedBlocks
        guard move.source.allSatisfy(blocks.indices.contains), (0...blocks.count).contains(move.destination) else { return }
        for index in move.source where move.shift != 0 {
            blocks[index].indent = max(0, min(blocks[index].indent + move.shift, BlockEditing.maxIndent))
            blocks[index].updatedAt = .now
        }
        reorderBlocks(in: page, fromOffsets: move.source, toOffset: move.destination)
    }

    /// Puts the page's blocks in this order; any left out go last, as they were.
    public func arrange(_ page: Page, as order: [UUID]) {
        let place = Dictionary(order.enumerated().map { ($1, $0) }) { first, _ in first }
        let blocks = page.orderedBlocks.enumerated().sorted { (place[$0.element.uuid] ?? order.count + $0.offset) < (place[$1.element.uuid] ?? order.count + $1.offset) }.map(\.element)
        guard let keys = try? FractionalIndex.keys(count: blocks.count) else { return }
        for (block, key) in zip(blocks, keys) where block.sortKey != key { block.sortKey = key }
        refreshPlainText(of: page)
    }

    /// Where each block is, to put it back after sorting.
    public func blockKeys(of page: Page) -> [UUID: String] {
        Dictionary((page.blocks ?? []).map { ($0.uuid, $0.sortKey) }) { first, _ in first }
    }

    public func putBack(blockKeys keys: [UUID: String], in page: Page) {
        for block in page.blocks ?? [] { if let key = keys[block.uuid], block.sortKey != key { block.sortKey = key } }
        refreshPlainText(of: page)
    }

    /// Adds lines at the end of a section (of the whole list with none), one block each. The empty
    /// line a new list starts with is written in first.
    @discardableResult
    public func add(_ lines: [Checklist.Line], to page: Page, under section: Block? = nil) -> [Block] {
        let blocks = page.orderedBlocks
        var last: Block?
        if let section, let index = blocks.firstIndex(where: { $0.uuid == section.uuid }) {
            last = blocks[(index + 1)...].prefix { !$0.checklistItem.isSection }.last ?? section
        } else {
            last = blocks.last { !$0.checklistItem.isBlank }
        }
        var blank = blocks.allSatisfy(\.checklistItem.isBlank) ? blocks.first { $0.type == .todo } : nil
        var made: [Block] = []
        for line in lines {
            let block: Block
            if let first = blank, !line.isSection {
                block = first
                block.plainText = line.text
                block.updatedAt = .now
                blank = nil
            } else {
                block = insertBlock(in: page, after: last, type: line.isSection ? .heading3 : .todo, text: line.text)
            }
            if line.isDone { block.isChecked = true }
            made.append(block)
            last = block
        }
        refreshPlainText(of: page)
        return made
    }
}
