import Foundation
import SwiftData
import JotfolkCore

// PDFs in pages: the file is stored once as an Asset; handwriting lives per page in
// PDFPageAnnotation records, so the original is never changed.

extension PageRepository {
    /// Inserts a PDF after `previous` (`nil` = at the top of the page).
    @discardableResult
    public func insertPDF(in page: Page, after previous: Block?, data: Data, filename: String, pageCount: Int) -> Block {
        let asset = Asset(kind: .pdf, filename: filename)
        asset.data = data
        asset.pageCount = pageCount
        context.insert(asset)
        let block = insertBlock(in: page, after: previous, type: .pdf, indent: previous?.indent ?? 0)
        block.asset = asset
        block.plainText = filename
        refreshPlainText(of: page)
        return block
    }

    /// The handwriting on one page of a PDF, if any.
    public func annotation(of asset: Asset, page index: Int) -> PDFPageAnnotation? {
        (asset.annotations ?? []).first { $0.pageIndex == index && !$0.isDeleted }
    }

    /// Stores the handwriting on one page; an empty drawing removes the record.
    public func setAnnotation(of asset: Asset, page index: Int, drawing: Data, isEmpty: Bool) {
        if let existing = annotation(of: asset, page: index) {
            if isEmpty {
                existing.asset = nil
                context.delete(existing)
            } else if existing.drawing != drawing {
                existing.drawing = drawing
                existing.updatedAt = .now
            }
        } else if !isEmpty {
            let annotation = PDFPageAnnotation(pageIndex: index)
            annotation.drawing = drawing
            context.insert(annotation)
            annotation.asset = asset
        }
        for block in asset.blocks ?? [] {
            block.updatedAt = .now
            block.page?.updatedAt = .now
        }
    }

    /// How many pages of a PDF have handwriting.
    public func annotatedPageCount(of asset: Asset) -> Int {
        (asset.annotations ?? []).filter { !$0.isDeleted }.count
    }
}
