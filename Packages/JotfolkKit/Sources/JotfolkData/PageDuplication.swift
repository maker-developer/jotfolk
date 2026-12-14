import Foundation
import SwiftData
import JotfolkCore

// Copies of pages and blocks: "Duplicate" on a page, and on blocks picked together.

extension PageRepository {
    /// Makes a copy of a document page right after it, with its blocks, drawings, PDFs (and the
    /// handwriting on them) and subpages. Links between the copied pages point to the copies;
    /// an embedded database still shows the original one. Reminders are not copied, so an alarm
    /// doesn't ring twice.
    @discardableResult
    public func duplicate(_ page: Page, title: String? = nil) -> Page {
        var copies: [UUID: Page] = [:]
        let copy = copyTree(page, under: page.parent, title: title ?? page.title, into: &copies)
        // Right after the original among its siblings.
        let siblings = (page.parent?.visibleChildren ?? rootPages()).filter { $0.uuid != copy.uuid }
        if let index = siblings.firstIndex(where: { $0.uuid == page.uuid }) {
            let upper = index + 1 < siblings.count ? siblings[index + 1].sortKey : nil
            if let key = try? FractionalIndex.key(between: page.sortKey, and: upper) { copy.sortKey = key }
        }
        for duplicate in copies.values {
            for block in duplicate.blocks ?? [] where block.type == .pageLink {
                if let target = block.linkedPageID, let moved = copies[target] { block.linkedPageID = moved.uuid }
            }
        }
        return copy
    }

    /// Copies blocks into `page` after `previous`, in order, keeping their content and
    /// indentation. Answers the new blocks.
    @discardableResult
    public func copyBlocks(_ blocks: [Block], into page: Page, after previous: Block?) -> [Block] {
        var last = previous
        var made: [Block] = []
        for source in blocks {
            let block = insertBlock(in: page, after: last, type: source.type, indent: source.indent)
            fill(block, from: source, keepsReminder: true)
            made.append(block)
            last = block
        }
        refreshPlainText(of: page)
        return made
    }

    private func copyTree(_ page: Page, under parent: Page?, title: String, into copies: inout [UUID: Page]) -> Page {
        let siblings = parent?.visibleChildren ?? rootPages()
        let copy = Page(title: title, icon: page.icon, kind: .document, sortKey: FractionalIndex.key(after: siblings.last?.sortKey))
        context.insert(copy)
        copy.parent = parent
        copy.pageStyle = page.pageStyle
        if let cover = cover(of: page) {
            let asset = Asset(kind: cover.kind, filename: cover.filename)
            asset.data = cover.data
            context.insert(asset)
            copy.coverAssetUUID = asset.uuid
        }
        copies[page.uuid] = copy
        var previous: Block?
        for source in page.orderedBlocks {
            let block = Block(type: source.type, sortKey: FractionalIndex.key(after: previous?.sortKey), indent: source.indent)
            context.insert(block)
            block.page = copy
            fill(block, from: source, keepsReminder: false)
            previous = block
        }
        refreshPlainText(of: copy)
        for child in page.visibleChildren where child.kind == .document {
            _ = copyTree(child, under: copy, title: child.title, into: &copies)
        }
        return copy
    }

    /// Gives `block` the content of `source`: text, formatting, state, payload, and its own copy
    /// of a drawing or a PDF (a picture is shared, since it never changes).
    private func fill(_ block: Block, from source: Block, keepsReminder: Bool) {
        block.type = source.type
        block.plainText = source.plainText
        block.richText = source.richText
        block.isChecked = source.isChecked
        block.isCollapsed = source.isCollapsed
        block.payload = source.payload
        if !keepsReminder { block.reminderTime = nil }
        if let canvas = source.canvas {
            let copy = PageCanvas(height: canvas.height, paper: canvas.paper)
            copy.drawing = canvas.drawing
            copy.thumbnail = canvas.thumbnail
            copy.recognizedText = canvas.recognizedText
            context.insert(copy)
            block.canvas = copy
        }
        if let asset = source.asset {
            if asset.kind == .pdf {
                let copy = Asset(kind: .pdf, filename: asset.filename)
                copy.data = asset.data
                copy.pageCount = asset.pageCount
                copy.thumbnail = asset.thumbnail
                context.insert(copy)
                for note in asset.annotations ?? [] where !note.isDeleted {
                    let annotation = PDFPageAnnotation(pageIndex: note.pageIndex)
                    annotation.drawing = note.drawing
                    context.insert(annotation)
                    annotation.asset = copy
                }
                block.asset = copy
            } else {
                block.asset = asset
            }
        }
        block.updatedAt = .now
    }
}
