import Foundation
import SwiftData
import JotfolkCore

// Pages that still show Markdown symbols ("## Title", "- **word**") as text, as some AI answers
// and pasted notes leave them: turns those blocks into real headings, lists and formatting.

extension PageRepository {
    /// The kinds of block whose text can hold Markdown to convert.
    nonisolated private static let convertible: Set<BlockType> = [
        .paragraph, .heading1, .heading2, .heading3, .bulleted, .numbered, .todo, .toggle, .quote, .callout,
    ]

    /// True when some block of the page still shows Markdown as text.
    public func hasMarkdown(in page: Page) -> Bool {
        page.orderedBlocks.contains { Self.convertible.contains($0.type) && MarkdownBlocks.containsMarkdown($0.plainText) }
    }

    /// Converts every block that still shows Markdown, in place: its first line keeps the block,
    /// further lines become new blocks right after it. Returns how many blocks were converted.
    @discardableResult
    public func convertMarkdown(in page: Page) -> Int {
        var converted = 0
        for block in page.orderedBlocks where Self.convertible.contains(block.type) && MarkdownBlocks.containsMarkdown(block.plainText) {
            let lines = MarkdownBlocks.lines(block.plainText, as: block.type)
            let base = block.indent
            var previous: Block = block
            var reusedBlock = false
            for line in lines {
                if line.type == .table, let table = TableContent(markdown: line.text) {
                    previous = insertTable(in: page, after: previous, content: table)
                    continue
                }
                let target: Block
                if !reusedBlock {
                    target = block
                    reusedBlock = true
                    setType(block, line.type)
                } else {
                    target = insertBlock(in: page, after: previous, type: line.type, text: "")
                }
                setText(target, line.text, rich: line.rich)
                setIndent(target, base + line.indent)
                if line.type == .todo { setChecked(target, line.isChecked) }
                if line.type == .code, let language = line.language { setCodeLanguage(target, language) }
                previous = target
            }
            // Nothing of it was text (a table on its own): the table replaces the block.
            if !reusedBlock { deleteBlock(block) }
            converted += 1
        }
        if converted > 0 { refreshPlainText(of: page) }
        return converted
    }
}
