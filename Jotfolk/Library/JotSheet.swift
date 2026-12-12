import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// Quick capture (the jot field on Home on iPad and Mac): the first line becomes the page
/// title, the rest its first paragraph. On iPhone the bar above the tabs is Jot, the assistant,
/// and new pages start from + instead.
enum Jot {
    /// Creates a top-level page from jotted text. Returns `nil` for blank text.
    @discardableResult
    static func create(from text: String, in context: ModelContext) -> Page? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lines = text.split(separator: "\n", maxSplits: 1).map(String.init)
        let repository = PageRepository(context: context)
        let page = repository.createPage(title: lines[0])
        if lines.count > 1 {
            let rest = lines[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !rest.isEmpty { repository.appendBlock(to: page, text: rest) }
        }
        return page
    }
}
