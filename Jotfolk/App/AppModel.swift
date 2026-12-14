import Foundation
import Observation
import JotfolkData

/// What the sidebar has selected; drives the detail column on iPad and Mac.
enum SidebarItem: Hashable {
    case home
    case today
    case marketplace
    case trash
    case page(UUID)
}

/// The iPhone tabs.
enum AppTab: Hashable {
    case home
    case today
    case pages
    case marketplace
    case jot
}

/// A screen pushed onto a tab's navigation stack on iPhone.
enum Route: Hashable {
    case page(UUID)
    case trash
    /// The open conversation with Jot, full screen (iPhone).
    case jotChat
}

/// App-wide UI state shared by the sidebar, the tabs, the detail column and the menu commands.
///
/// iPad and Mac use a split view driven by `selection`. iPhone uses tabs, each with its own
/// navigation stack; `open(_:)` pushes onto the current tab so callers don't need to know which.
@Observable
final class AppModel {
    /// Set by the root view: `true` when the tab layout is showing.
    var usesTabs = false

    var selection: SidebarItem? = .home
    /// Pages whose subpages are shown in the page tree.
    var expandedPages: Set<UUID> = []
    /// Bumped by the New Page command; the root view creates the page.
    var newPageRequest = 0
    /// A page to open as soon as the layout is ready (set when a reminder is tapped).
    var pendingPageID: UUID?
    /// A page whose comments should open as soon as it shows (from the bell).
    var pendingCommentsPageID: UUID?

    /// Whether Jot, the assistant, shows as the side panel (iPad and Mac). On iPhone Jot has
    /// its own tab.
    var isAssistantPresented = false
    /// The page the person last had open, which Jot looks at from its own tab on iPhone.
    var lastPageID: UUID?
    /// The conversation with Jot. Kept here so it survives closing and reopening the panel.
    let assistant: AssistantModel

    init(assistant: AssistantModel) {
        self.assistant = assistant
    }

    var tab: AppTab = .home
    var homePath: [Route] = []
    var todayPath: [Route] = []
    var pagesPath: [Route] = []
    var jotPath: [Route] = []
    /// The Home card the last page was opened from, so it can grow out of it (iPhone).
    var zoomSource: PageZoomSource?

    /// Shows a page: pushes it on iPhone, selects it in the sidebar elsewhere.
    func open(_ page: Page) {
        for ancestor in page.ancestors {
            expandedPages.insert(ancestor.uuid)
        }
        show(.page(page.uuid))
    }

    /// Opens Jot on its current conversation: the Jot tab on iPhone, the side panel elsewhere.
    func openJot() {
        if usesTabs {
            isAssistantPresented = false
            tab = .jot
            if jotPath.last != .jotChat { jotPath = [.jotChat] }
        } else {
            isAssistantPresented = true
        }
    }

    /// ⌘J and the sidebar's Jot row: the side panel opens or closes; on iPhone, the Jot tab.
    func toggleJot() {
        if usesTabs {
            openJot()
        } else {
            isAssistantPresented.toggle()
        }
    }

    func show(_ route: Route) {
        if usesTabs {
            // The marketplace keeps its own screens; pages open on Home.
            if tab == .marketplace { tab = .home }
            var path = currentPath
            if path.last != route { path.append(route) }
            currentPath = path
        } else {
            switch route {
            case .page(let id): selection = .page(id)
            case .trash: selection = .trash
            case .jotChat: isAssistantPresented = true
            }
        }
    }

    /// Leaves a page that is going away (trashed): pops it on iPhone, returns home elsewhere.
    /// Whether a page is still on screen, or in a navigation stack to go back to.
    func isShowing(pageID id: UUID) -> Bool {
        if usesTabs {
            return [homePath, todayPath, pagesPath, jotPath].contains { $0.contains(.page(id)) }
        }
        return selection == .page(id)
    }

    func leave(pageIDs ids: Set<UUID>) {
        let isGone: (Route) -> Bool = { route in
            if case .page(let id) = route { ids.contains(id) } else { false }
        }
        if let index = homePath.firstIndex(where: isGone) { homePath.removeSubrange(index...) }
        if let index = todayPath.firstIndex(where: isGone) { todayPath.removeSubrange(index...) }
        if let index = pagesPath.firstIndex(where: isGone) { pagesPath.removeSubrange(index...) }
        if let index = jotPath.firstIndex(where: isGone) { jotPath.removeSubrange(index...) }
        if let selected = selectedPageID, ids.contains(selected) {
            selection = .home
        }
    }

    /// The page in front of the person, which Jot treats as "this page".
    var visiblePageID: UUID? {
        if usesTabs {
            if case .page(let id) = currentPath.last { return id }
            return nil
        }
        return selectedPageID
    }

    var selectedPageID: UUID? {
        if case .page(let id) = selection { id } else { nil }
    }

    private var currentPath: [Route] {
        get {
            switch tab {
            case .home: homePath
            case .today: todayPath
            case .pages: pagesPath
            case .jot: jotPath
            case .marketplace: []
            }
        }
        set {
            switch tab {
            case .home: homePath = newValue
            case .today: todayPath = newValue
            case .pages: pagesPath = newValue
            case .jot: jotPath = newValue
            case .marketplace: homePath = newValue
            }
        }
    }
}
