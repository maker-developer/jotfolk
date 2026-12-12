import Foundation
import SwiftData
import JotfolkCore

// Block editing: insert, change and reorder the blocks of a page. Every change marks the
// page as edited and keeps its search text current.

extension PageRepository {
    /// Inserts a block right after `previous` (`nil` = at the top of the page).
    @discardableResult
    public func insertBlock(
        in page: Page,
        after previous: Block?,
        type: BlockType = .paragraph,
        text: String = "",
        indent: Int = 0
    ) -> Block {
        let blocks = page.orderedBlocks
        let lower = previous?.sortKey
        let upper: String?
        if let previous, let index = blocks.firstIndex(where: { $0.uuid == previous.uuid }) {
            upper = index + 1 < blocks.count ? blocks[index + 1].sortKey : nil
        } else {
            upper = blocks.first?.sortKey
        }
        let key = (try? FractionalIndex.key(between: lower, and: upper)) ?? FractionalIndex.key(after: blocks.last?.sortKey)
        let block = Block(type: type, plainText: text, sortKey: key, indent: max(0, min(indent, BlockEditing.maxIndent)))
        context.insert(block)
        block.page = page
        refreshPlainText(of: page)
        return block
    }

    public func setText(_ block: Block, _ text: String) {
        guard block.plainText != text else { return }
        block.plainText = text
        touch(block)
    }

    public func setType(_ block: Block, _ type: BlockType) {
        guard block.type != type else { return }
        block.type = type
        if type != .todo { block.isChecked = false }
        if type != .toggle { block.isCollapsed = false }
        touch(block)
    }

    public func setIndent(_ block: Block, _ indent: Int) {
        let indent = max(0, min(indent, BlockEditing.maxIndent))
        guard block.indent != indent else { return }
        block.indent = indent
        touch(block)
    }

    public func setChecked(_ block: Block, _ isChecked: Bool) {
        block.isChecked = isChecked
        touch(block)
    }

    public func setCollapsed(_ block: Block, _ isCollapsed: Bool) {
        block.isCollapsed = isCollapsed
        block.updatedAt = .now
    }

    public func deleteBlock(_ block: Block) {
        let page = block.page
        block.page = nil
        context.delete(block)
        if let page { refreshPlainText(of: page) }
    }

    /// Moves a block one place up (`-1`) or down (`+1`) among the page's blocks.
    public func moveBlock(_ block: Block, by offset: Int) {
        guard let page = block.page else { return }
        var blocks = page.orderedBlocks
        guard let index = blocks.firstIndex(where: { $0.uuid == block.uuid }) else { return }
        let target = index + offset
        guard target >= 0, target < blocks.count else { return }
        blocks.remove(at: index)
        blocks.insert(block, at: target)
        let lower = target > 0 ? blocks[target - 1].sortKey : nil
        let upper = target + 1 < blocks.count ? blocks[target + 1].sortKey : nil
        if let key = try? FractionalIndex.key(between: lower, and: upper) {
            block.sortKey = key
        } else {
            // Equal neighbors (concurrent edits): renumber the whole page.
            let keys = (try? FractionalIndex.keys(count: blocks.count)) ?? []
            for (block, key) in zip(blocks, keys) { block.sortKey = key }
        }
        touch(block)
    }

    private func touch(_ block: Block) {
        block.updatedAt = .now
        if let page = block.page { refreshPlainText(of: page) }
    }
}
