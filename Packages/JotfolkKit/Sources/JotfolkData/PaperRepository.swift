import Foundation
import SwiftData
import JotfolkCore

// Documents on paper: a page with a `.paper` block first, and its paragraphs as any page's blocks.

extension Page {
    /// How its paper is set up, when it's a document like Word's.
    public var paperBlock: Block? { (blocks ?? []).first { $0.typeRaw == BlockType.paper.rawValue } }
    /// How its slides are set up, when it's a presentation.
    public var deckBlock: Block? { (blocks ?? []).first { $0.typeRaw == BlockType.deck.rawValue } }
    /// Its slides, in order.
    public var slideBlocks: [Block] { orderedBlocks.filter { $0.type == .slide } }
}

extension PageRepository {
    /// The icons the two formats are made with, as `Glyph` names them.
    public static let paperIcon = "paper-sheet", deckIcon = "slides"

    // MARK: Making

    /// A new document. With nothing in it, it starts with an empty line.
    @discardableResult
    public func makePaper(title: String = "", parent: Page? = nil, setup: PaperSetup = PaperSetup(), parts: [PaperPart] = []) -> Page {
        let page = createPage(title: title, icon: Self.paperIcon, parent: parent)
        bring(PaperDocument(title: title, setup: setup, parts: parts), into: page)
        return page
    }

    /// Lays an ordinary page on paper: its blocks stay as they are.
    @discardableResult
    public func layOnPaper(_ page: Page, setup: PaperSetup = PaperSetup()) -> Block {
        if let block = page.paperBlock { return block }
        let block = insertBlock(in: page, after: nil, type: .paper)
        block.paperSetup = setup
        if page.icon == nil || page.icon == "file-text" { page.icon = Self.paperIcon }
        return block
    }

    /// An ordinary page again, with the same words.
    public func takeOffPaper(_ page: Page) {
        guard let block = page.paperBlock else { return }
        deleteBlock(block)
        if page.icon == Self.paperIcon { page.icon = nil }
    }

    public func setPaper(_ block: Block, _ setup: PaperSetup) {
        guard block.type == .paper, block.paperSetup != setup || block.payload.isEmpty else { return }
        block.paperSetup = setup
        block.updatedAt = .now
        block.page?.updatedAt = .now
    }

    public func setLook(_ block: Block, _ look: ParagraphLook) {
        guard block.paragraphLook != look else { return }
        block.paragraphLook = look
        block.updatedAt = .now
        block.page?.updatedAt = .now
    }

    // MARK: To and from a file

    /// Puts a document in a page, over whatever it had written. The page's name stays.
    public func bring(_ document: PaperDocument, into page: Page) {
        for block in page.orderedBlocks { block.page = nil; context.delete(block) }
        var key: String?
        // All at once: refreshing the page's words after each would take forever on a long one.
        func add(_ type: BlockType) -> Block {
            key = FractionalIndex.key(after: key)
            let block = Block(type: type, sortKey: key!)
            context.insert(block)
            block.page = page
            return block
        }
        add(.paper).paperSetup = document.setup
        for part in document.parts { fill(add(Self.type(of: part)), with: part) }
        if document.parts.isEmpty { _ = add(.paragraph) }
        refreshPlainText(of: page)
    }

    /// Adds a part of a document after a block.
    @discardableResult
    public func insertPart(_ part: PaperPart, in page: Page, after previous: Block?) -> Block {
        let block = insertBlock(in: page, after: previous, type: Self.type(of: part))
        fill(block, with: part)
        block.updatedAt = .now
        refreshPlainText(of: page)
        return block
    }

    private static func type(of part: PaperPart) -> BlockType {
        switch part {
        case .paragraph(let paragraph): paragraph.type.hasText ? paragraph.type : .paragraph
        case .table: .table
        case .picture: .image
        case .rule: .divider
        case .contents: .tableOfContents
        case .equation: .equation
        }
    }

    private func fill(_ block: Block, with part: PaperPart) {
        switch part {
        case .paragraph(let paragraph):
            block.plainText = paragraph.text
            block.rich = paragraph.rich.normalized(textLength: paragraph.text.utf16.count)
            block.indent = max(0, min(paragraph.indent, BlockEditing.maxIndent))
            block.isChecked = paragraph.isChecked
            if !paragraph.look.isEmpty { block.paragraphLook = paragraph.look }
        case .table(let table):
            block.table = table
            block.plainText = table.plainText
        case .picture(let picture):
            let asset = Asset(kind: .image, filename: "picture.\(picture.mime == "image/png" ? "png" : "jpg")")
            asset.data = picture.data
            context.insert(asset)
            block.asset = asset
            block.plainText = picture.words
            let look = ParagraphLook(align: picture.align == .center ? nil : picture.align, width: picture.share)
            if !look.isEmpty { block.paragraphLook = look }
        case .rule, .contents: break
        case .equation(let formula, _): block.plainText = formula
        }
    }

    /// The page as a document on its own, to write a .docx or to lay it out. `picture` draws what
    /// isn't words (a photo, a drawing, a formula, a spreadsheet); what it can't, is left out or named.
    /// An ordinary page works too, on A4 and with its title on top.
    public func paperDocument(of page: Page, picture: (Block) -> PaperPicture?) -> PaperDocument {
        var parts: [PaperPart] = []
        let setup = page.paperBlock?.paperSetup
        if setup == nil, !page.title.isEmpty { parts.append(.paragraph(PaperParagraph(.paragraph, page.title, look: ParagraphLook(role: .title)))) }
        func note(_ text: String) { if !text.isEmpty { parts.append(.paragraph(PaperParagraph(.paragraph, text))) } }
        for block in page.orderedBlocks {
            switch block.type {
            case .paper, .deck, .columns, .columnBreak: continue
            case .table: parts.append(.table(block.table))
            case .divider: parts.append(.rule)
            case .tableOfContents: parts.append(.contents)
            case .equation: parts.append(.equation(block.plainText, picture(block)))
            case .image, .canvas:
                if var drawn = picture(block) {
                    let look = block.paragraphLook
                    drawn.share = look.width ?? drawn.share
                    drawn.align = look.align ?? drawn.align
                    if drawn.words.isEmpty { drawn.words = block.plainText }
                    parts.append(.picture(drawn))
                }
            case .sheet:
                let book = block.workbook
                for index in book.sheets.indices {
                    let rows = book.shownValues(sheet: index)
                    guard !rows.isEmpty else { continue }
                    if book.sheets.count > 1 { note(book.sheets[index].name) }
                    parts.append(.table(TableContent(rows: Array(rows.prefix(TableContent.maxRows).map { Array($0.prefix(TableContent.maxColumns)) }))))
                }
            case .pageLink: note(block.linkedPageID.flatMap { self.page(with: $0) }.map { "→ " + $0.title } ?? "")
            case .bookmark: note([block.bookmark?.title, block.bookmark?.url].compactMap { $0 }.joined(separator: " · "))
            case .pdf, .file, .audio: note(block.asset?.filename ?? "")
            case .databaseEmbed: note(block.linkedPageID.flatMap { self.page(with: $0) }?.title ?? "")
            case .slide: note(block.slide.plainText)
            // Its notes are the blocks after it: the recording has no place on paper.
            case .meeting: continue
            default:
                parts.append(.paragraph(PaperParagraph(block.type, block.plainText, rich: block.rich, indent: block.indent, isChecked: block.isChecked, look: block.paragraphLook)))
            }
        }
        return PaperDocument(title: page.title, setup: setup ?? PaperSetup(), parts: parts)
    }
}
