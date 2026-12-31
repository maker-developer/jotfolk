import Foundation
import SwiftData
import JotfolkCore

// Handwriting canvases: insert one in a page, save its drawing, change its height and paper.

extension PageRepository {
    /// Inserts an empty canvas after `previous` (`nil` = at the top of the page).
    @discardableResult
    public func insertCanvas(
        in page: Page,
        after previous: Block?,
        paper: PaperStyle = .dots,
        height: Double = CanvasMetrics.defaultHeight
    ) -> Block {
        let canvas = PageCanvas(height: CanvasMetrics.clamped(height), paper: paper)
        context.insert(canvas)
        let block = insertBlock(in: page, after: previous, type: .canvas)
        block.canvas = canvas
        return block
    }

    /// Stores a drawing (`PKDrawing.dataRepresentation()`). Only this changes the canvas's
    /// `updatedAt`, so views can tell a new drawing from a new height or paper.
    public func setDrawing(_ canvas: PageCanvas, _ data: Data) {
        guard canvas.drawing != data else { return }
        canvas.drawing = data
        canvas.updatedAt = .now
        markEdited(canvas)
    }

    public func setHeight(_ canvas: PageCanvas, _ height: Double) {
        let height = CanvasMetrics.clamped(height)
        guard canvas.height != height else { return }
        canvas.height = height
        markEdited(canvas)
    }

    public func setPaper(_ canvas: PageCanvas, _ paper: PaperStyle) {
        guard canvas.paper != paper else { return }
        canvas.paper = paper
        markEdited(canvas)
    }

    /// Stores what lies on a canvas besides its ink; its words become the block's, for search.
    public func setBoard(_ block: Block, _ board: Board) {
        guard block.type == .canvas, block.board != board else { return }
        block.board = board
        block.plainText = board.plainText
        block.updatedAt = .now
        block.page?.updatedAt = .now
        if let page = block.page { refreshPlainText(of: page) }
    }

    /// Adds a photo to a canvas and answers its key.
    public func addPicture(_ data: Data, to canvas: PageCanvas) -> String {
        let key = UUID().uuidString
        var pictures = canvas.pictures
        pictures[key] = data
        canvas.pictures = pictures
        canvas.updatedAt = .now
        markEdited(canvas)
        return key
    }

    private func markEdited(_ canvas: PageCanvas) {
        guard let block = canvas.block else { return }
        block.updatedAt = .now
        block.page?.updatedAt = .now
    }
}

extension PageCanvas {
    /// The photos on the canvas, by key, packed in one file so they sync as the drawing does:
    /// it goes up again only when a photo is added. (Kept in `thumbnail`, never used for one.)
    public var pictures: [String: Data] {
        get { thumbnail.flatMap { try? PropertyListDecoder().decode([String: Data].self, from: $0) } ?? [:] }
        set {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            thumbnail = newValue.isEmpty ? nil : try? encoder.encode(newValue)
        }
    }
}
