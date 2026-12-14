import Foundation
import SwiftData
import JotfolkCore

// Versions of a page: taking a snapshot of it, and putting one back.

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
                asset: block.asset?.uuid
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
            if [.image, .pdf, .file, .audio].contains(type), let id = item.asset, asset(with: id) == nil {
                continue
            }
            let block: Block
            if let found = existing[item.id] {
                block = found
            } else {
                block = Block(type: type)
                context.insert(block)
                block.page = page
            }
            kept.insert(block.uuid)
            block.typeRaw = item.type
            block.plainText = item.text
            block.richText = item.rich
            block.indent = item.indent
            block.isChecked = item.checked
            block.isCollapsed = item.collapsed
            block.payload = item.payload
            if index < keys.count { block.sortKey = keys[index] }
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
                canvas.updatedAt = .now
            }
            if let id = item.asset, block.asset?.uuid != id {
                block.asset = asset(with: id)
            }
            block.updatedAt = .now
        }
        for block in page.orderedBlocks where !kept.contains(block.uuid) {
            deleteBlock(block)
        }
        refreshPlainText(of: page)
    }

    private func asset(with uuid: UUID) -> Asset? {
        var descriptor = FetchDescriptor<Asset>(predicate: #Predicate { $0.uuid == uuid })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}
