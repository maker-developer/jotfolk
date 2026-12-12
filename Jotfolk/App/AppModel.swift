import Foundation
import Observation
import JotfolkData

/// What the sidebar has selected; drives the detail column.
enum SidebarItem: Hashable {
    case home
    case trash
    case page(UUID)
}

/// App-wide UI state shared by the sidebar, the detail column and the menu commands.
@Observable
final class AppModel {
    var selection: SidebarItem? = .home
    /// Pages whose subpages are shown in the sidebar.
    var expandedPages: Set<UUID> = []
    /// Bumped by the New Page command; the root view creates the page.
    var newPageRequest = 0

    /// Selects a page and expands its ancestors so it is visible in the sidebar.
    func open(_ page: Page) {
        for ancestor in page.ancestors {
            expandedPages.insert(ancestor.uuid)
        }
        selection = .page(page.uuid)
    }

    var selectedPageID: UUID? {
        if case .page(let id) = selection { id } else { nil }
    }
}
