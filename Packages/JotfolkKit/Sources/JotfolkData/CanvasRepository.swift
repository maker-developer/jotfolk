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

    private func markEdited(_ canvas: PageCanvas) {
        guard let block = canvas.block else { return }
        block.updatedAt = .now
        block.page?.updatedAt = .now
    }
}
