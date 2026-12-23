import Foundation
import SwiftData
import JotfolkCore

// Presentations: a page with a `.deck` block first and a `.slide` block for each slide. A slide's
// photos and what's drawn on it by hand are in its block's canvas, as a drawing's are.

extension PageRepository {
    // MARK: Making

    /// A new presentation. With no slides, it starts with an empty cover.
    @discardableResult
    public func makeDeck(title: String = "", parent: Page? = nil, setup: DeckSetup = DeckSetup(), slides: [Slide] = []) -> Page {
        let page = createPage(title: title, icon: Self.deckIcon, parent: parent)
        bring(Presentation(title: title, setup: setup, pages: (slides.isEmpty ? [Slide(layout: .title)] : slides).map { Presentation.Page($0) }), into: page)
        return page
    }

    public func setDeck(_ block: Block, _ setup: DeckSetup) {
        guard block.type == .deck, block.deckSetup != setup || block.payload.isEmpty else { return }
        block.deckSetup = setup
        block.updatedAt = .now
        block.page?.updatedAt = .now
    }

    public func setSlide(_ block: Block, _ slide: Slide) {
        guard block.type == .slide, block.slide != slide || block.payload.isEmpty else { return }
        block.slide = slide
        block.plainText = slide.plainText
        block.updatedAt = .now
        if let page = block.page { refreshPlainText(of: page) }
    }

    /// Adds a slide after another, or first.
    @discardableResult
    public func insertSlide(in page: Page, after previous: Block?, _ slide: Slide) -> Block {
        let block = insertBlock(in: page, after: previous ?? page.deckBlock, type: .slide)
        setSlide(block, slide)
        return block
    }

    /// The same slide again, right after it, photos and ink too. What's on it keeps its ids, so
    /// `morph` can follow it from one to the other.
    @discardableResult
    public func duplicateSlide(_ block: Block) -> Block? {
        guard block.type == .slide, let page = block.page else { return nil }
        return copyBlocks([block], into: page, after: block).first
    }

    /// Moves a slide to a place among the slides.
    public func moveSlide(_ block: Block, to index: Int) {
        guard let page = block.page else { return }
        let others = page.slideBlocks.filter { $0.uuid != block.uuid }
        let index = min(max(index, 0), others.count)
        let lower = index == 0 ? page.deckBlock?.sortKey : others[index - 1].sortKey, upper = index < others.count ? others[index].sortKey : nil
        guard let key = try? FractionalIndex.key(between: lower, and: upper) else { return }
        block.sortKey = key
        block.updatedAt = .now
        refreshPlainText(of: page)
    }

    // MARK: Photos and ink

    /// The canvas where a slide keeps its photos and its ink, made when it's first needed.
    public func slideCanvas(_ block: Block) -> PageCanvas {
        if let canvas = block.canvas { return canvas }
        let canvas = PageCanvas(height: 540, paper: .blank)
        context.insert(canvas)
        block.canvas = canvas
        return canvas
    }

    /// Keeps a photo with a slide and answers its key, for `SlideItem.picture`.
    public func addSlidePicture(_ data: Data, to block: Block) -> String { addPicture(data, to: slideCanvas(block)) }

    // MARK: To and from a file

    /// Puts a presentation in a page, over whatever it had. The page's name stays.
    public func bring(_ presentation: Presentation, into page: Page) {
        for block in page.orderedBlocks { block.page = nil; context.delete(block) }
        var key = FractionalIndex.key(after: nil)
        let deck = Block(type: .deck, sortKey: key)
        context.insert(deck)
        deck.page = page
        deck.deckSetup = presentation.setup
        for one in presentation.pages {
            key = FractionalIndex.key(after: key)
            let block = Block(type: .slide, sortKey: key)
            context.insert(block)
            block.page = page
            block.slide = one.slide
            block.plainText = one.slide.plainText
            if !one.pictures.isEmpty { slideCanvas(block).pictures = one.pictures }
        }
        refreshPlainText(of: page)
    }

    /// The page as a presentation on its own, to write a .pptx. `ink` draws what's written by hand
    /// on a slide as a picture the size of the slide.
    public func presentation(of page: Page, ink: (Block) -> Data?) -> Presentation {
        Presentation(title: page.title, setup: page.deckBlock?.deckSetup ?? DeckSetup(), pages: page.slideBlocks.map { block in
            let slide = block.slide, used = Set(slide.items.compactMap(\.picture))
            return Presentation.Page(slide, pictures: used.isEmpty ? [:] : (block.canvas?.pictures ?? [:]).filter { used.contains($0.key) }, ink: ink(block))
        })
    }
}
