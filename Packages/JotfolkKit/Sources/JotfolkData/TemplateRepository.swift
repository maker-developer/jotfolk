import Foundation
import SwiftData
import JotfolkCore

extension PageTemplate {
    /// A template with the shape of a page: its icon, headings, lists, to-dos (unchecked),
    /// tables and text, without pictures, drawings, PDFs, links or dates.
    @MainActor
    public init(from page: Page, name: String) {
        let blocks = page.orderedBlocks
            .filter { TemplateBlock.keeps($0.type) }
            .map { block in
                TemplateBlock(
                    block.type,
                    block.plainText,
                    indent: block.indent,
                    rich: block.richText.isEmpty ? nil : block.richText,
                    table: block.type == .table ? block.table : nil
                )
            }
        self.init(name: name, icon: page.icon, blocks: blocks)
    }
}

extension PageRepository {
    /// Fills a page with a template: its icon and title where the page has none, then its
    /// blocks at the end (a page with only an empty line gets them instead of it).
    public func apply(_ template: PageTemplate, to page: Page, date: String) {
        if page.icon == nil || page.icon?.isEmpty == true, let icon = template.icon {
            page.icon = icon
        }
        if page.title.trimmingCharacters(in: .whitespaces).isEmpty {
            let title = template.title(date: date)
            if !title.isEmpty { rename(page, to: title) }
        }
        var existing = page.orderedBlocks
        if existing.count == 1, let only = existing.first, only.type == .paragraph, only.plainText.isEmpty {
            deleteBlock(only)
            existing = []
        }
        var previous = existing.last
        for item in template.blocks where TemplateBlock.keeps(item.type) {
            let block = insertBlock(in: page, after: previous, type: item.type, text: item.text, indent: item.indent)
            if let rich = item.rich { block.richText = rich }
            if let table = item.table { block.table = table }
            previous = block
        }
        refreshPlainText(of: page)
        page.updatedAt = .now
    }
}
