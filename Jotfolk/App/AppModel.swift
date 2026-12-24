import Foundation
import Observation
import JotfolkData

/// What the sidebar has selected; drives the detail column on iPad and Mac.
enum SidebarItem: Hashable {
    case home
    case calendar
    /// Every folder and page, to look through and put in order.
    case library
    case folder(UUID)
    /// A folder that fills itself.
    case smart(UUID)
    case trash
    case page(UUID)
}

/// The iPhone tabs. `create` is the + at the bar's end: it makes a page and is never the
/// open tab.
enum AppTab: Hashable {
    case home
    case projects
    case calendar
    case jot
    case create
}

/// A screen pushed onto a tab's navigation stack on iPhone.
enum Route: Hashable {
    case page(UUID)
    case folder(UUID)
    case smart(UUID)
    case trash

    /// The page or folder it shows.
    var page: UUID? {
        switch self {
        case .page(let id), .folder(let id): id
        default: nil
        }
    }
}

/// App-wide UI state shared by the sidebar, the tabs, the detail column and the menu commands.
///
/// iPad and Mac use a split view driven by `selection`. iPhone uses tabs, each with its own
/// navigation stack; `open(_:)` pushes onto the current tab so callers don't need to know which.
@Observable
final class AppModel {
    /// Set by the root view: `true` when the tab layout is showing.
    var usesTabs = false

    var selection: SidebarItem? = .home {
        didSet {
            // Every place the sidebar leaves joins the way back (⌘[), as in a browser.
            guard selection != oldValue, !isTravelling, let oldValue else { return }
            backStack.append(oldValue)
            if backStack.count > Self.historyLimit { backStack.removeFirst() }
            forwardStack.removeAll()
        }
    }
    /// Places to go back and forward to (iPad and Mac), newest last.
    private(set) var backStack: [SidebarItem] = []
    private(set) var forwardStack: [SidebarItem] = []
    @ObservationIgnored private var isTravelling = false
    private static let historyLimit = 60
    /// Whether Quick Open (⌘K) shows.
    var isQuickOpenPresented = false
    /// Pages whose subpages are shown in the page tree.
    var expandedPages: Set<UUID> = []
    /// Bumped by the New Page command; the root view creates the page.
    var newPageRequest = 0
    /// A page to open as soon as the layout is ready (set when a reminder is tapped).
    var pendingPageID: UUID?
    /// A page whose comments should open as soon as it shows (from the bell).
    var pendingCommentsPageID: UUID?

    /// A to-do to go to in its page (from the bell or a reminder).
    var pendingBlock: PendingBlock?
    struct PendingBlock: Equatable {
        let page: UUID
        let block: UUID
    }

    /// Whether Jot, the assistant, shows as the side panel (iPad and Mac). On iPhone Jot has
    /// its own tab.
    var isAssistantPresented = false
    /// The page the person last had open, which Jot looks at from its own tab on iPhone.
    var lastPageID: UUID?
    /// The conversation with Jot. Kept here so it survives closing and reopening the panel.
    let assistant: AssistantModel

    init(assistant: AssistantModel) {
        self.assistant = assistant
        stage.app = self
        // From the start: Jot can be asked from any screen, before its own is ever opened.
        assistant.stage = stage
    }

    /// The menu floating over this window, by what was held.
    let floating = FloatingMenu()
    /// What's being carried over this window, and what was just done in Projects.
    let carry = Carry()
    /// Pages let go over a thread, for its field to take.
    var handedPages: [UUID] = []
    #if os(iOS)
    /// The same, from another app: photos, files, links and words.
    var handedGuests: [Guest] = []
    #endif
    let undo = UndoOffer()
    /// Where agents are seen working over this window.
    let stage = AgentStage()
    /// The calendar: the day looked at and how, and the tasks carried over it.
    let calendar = CalendarDesk()
    let dayCarry = DayCarry()
    @ObservationIgnored let library = LibraryReader()
    /// Home's widgets, for its screen and for Jot, who arranges them too.
    @ObservationIgnored private(set) lazy var home = HomeStore()

    var tab: AppTab = .home {
        didSet { if tab == .jot, oldValue != .jot { cameFrom = oldValue } }
    }
    /// The tab they were on before going to the thread, which is what they mean by "here".
    private(set) var cameFrom: AppTab = .home
    func path(of tab: AppTab) -> [Route] {
        switch tab {
        case .home: homePath
        case .projects: projectsPath
        case .calendar: calendarPath
        default: []
        }
    }
    var homePath: [Route] = []
    var calendarPath: [Route] = []
    var projectsPath: [Route] = []
    var jotPath: [Route] = []
    /// The drawer of agents, behind the thread.
    var isAssistantDrawerOpen = false
    /// The agent whose thread is open instead of Jot's.
    var openAgentID: UUID?

    /// Opens an agent's thread: Jot's tab on the phone, the side panel elsewhere.
    func openAgent(_ id: UUID) {
        openJot()
        openAgentID = id
    }
    /// Back in the app with a thread on screen: what it says has been seen.
    func sawThread() {
        guard usesTabs ? tab == .jot : isAssistantPresented else { return }
        if let openAgentID {
            Bell.shared.sawAgent(openAgentID)
            AgentNotices.clear(openAgentID)
        } else {
            BackgroundAnswer.clearNotice()
        }
    }
    /// Raised to put the cursor in the assistant's field (a new conversation from the drawer).
    var composerFocusRequest = 0
    /// Words to leave in the assistant's field, ready to send.
    var composerDraft: String?
    /// What + offers, before anything is made (iPhone).
    var isCreating = false
    /// The form of a to-do, a reminder or a project, once picked there.
    var createStep: CreateSheet.Step?
    /// The card each page on the way was opened from, so it can grow out of it and shrink back
    /// (iPhone).
    var zoomSources: [UUID: String] = [:]
    /// A code project whose history should open once its page shows.
    var projectHistoryRequest: UUID?
    /// A code project whose web preview should open once its page shows.
    var webPreviewRequest: UUID?

    /// Shows a page: pushes it on iPhone, selects it in the sidebar elsewhere.
    func open(_ page: Page, from source: String? = nil) {
        zoomSources[page.uuid] = source
        for ancestor in page.ancestors {
            expandedPages.insert(ancestor.uuid)
        }
        show(.page(page.uuid))
    }

    /// Opens a folder on what it holds.
    func openFolder(_ folder: Page, from source: String? = nil) {
        zoomSources[folder.uuid] = source
        show(.folder(folder.uuid))
    }

    /// Goes up from a folder to the one it's in: back, when that's where one came from.
    func leaveFolder(to parent: Page?) {
        guard usesTabs else {
            if let parent { parent.isFolder ? openFolder(parent) : open(parent) } else { selection = .library }
            return
        }
        let before = currentPath.dropLast().last
        if let parent {
            if before == .folder(parent.uuid) || before == .page(parent.uuid) { currentPath.removeLast() } else { parent.isFolder ? openFolder(parent) : open(parent) }
        } else if tab == .projects {
            projectsPath = []
        } else {
            projectsPath = []
            tab = .projects
        }
    }

    /// Opens a code project with its history of restore points over it.
    func openProjectHistory(of root: Page) {
        projectHistoryRequest = root.uuid
        open(root)
    }

    /// Opens the thread of whoever answers, Jot's unless it's been deleted: its tab on iPhone, the
    /// side panel elsewhere.
    func openJot() {
        openAgentID = Crew.shared.frontAgent?.id
        if usesTabs {
            isAssistantPresented = false
            tab = .jot
            // The chat is the tab itself: nothing pushed over it.
            jotPath = []
            isAssistantDrawerOpen = false
        } else {
            isAssistantPresented = true
        }
    }

    /// ⌘J and the sidebar's Jot row: the side panel opens or closes; on iPhone, the Jot tab.
    func toggleJot() {
        if usesTabs || openAgentID != Crew.shared.frontAgent?.id {
            openJot()
        } else {
            isAssistantPresented.toggle()
        }
    }

    /// Goes to Home, Today, the trash or a page: a tab on iPhone, the sidebar elsewhere.
    func go(to item: SidebarItem) {
        if usesTabs {
            switch item {
            case .home: tab = .home
            case .calendar: tab = .calendar
            case .library: tab = .projects
            case .folder(let id): show(.folder(id))
            case .smart(let id): show(.smart(id))
            case .trash: show(.trash)
            case .page(let id): show(.page(id))
            }
        } else {
            selection = item
        }
    }

    /// The page in front of the person, if it's a page.
    var pageInSight: UUID? {
        if usesTabs {
            if case .page(let id) = currentPath.last { return id }
        } else if case .page(let id) = selection { return id }
        return nil
    }

    /// Pages hide the tab bar; everything else shows it.
    var hasTabBar: Bool {
        guard usesTabs else { return false }
        if case .page = currentPath.last { return false }
        return true
    }

    var canGoBack: Bool { usesTabs ? !currentPath.isEmpty : !backStack.isEmpty }
    var canGoForward: Bool { !usesTabs && !forwardStack.isEmpty }

    /// ⌘[: the place before this one.
    func goBack() {
        if usesTabs {
            if !currentPath.isEmpty { currentPath.removeLast() }
            return
        }
        guard let item = backStack.popLast() else { return }
        if let selection { forwardStack.append(selection) }
        travel(to: item)
    }

    /// ⌘]: the place gone back from.
    func goForward() {
        guard !usesTabs, let item = forwardStack.popLast() else { return }
        if let selection { backStack.append(selection) }
        travel(to: item)
    }

    private func travel(to item: SidebarItem) {
        isTravelling = true
        selection = item
        isTravelling = false
    }

    func show(_ route: Route) {
        if usesTabs {
            var path = currentPath
            if path.last != route { path.append(route) }
            currentPath = path
        } else {
            switch route {
            case .page(let id): selection = .page(id)
            case .folder(let id): selection = .folder(id)
            case .smart(let id): selection = .smart(id)
            case .trash: selection = .trash
            }
        }
    }

    /// Leaves a page that is going away (trashed): pops it on iPhone, returns home elsewhere.
    /// Whether a page is still on screen, or in a navigation stack to go back to.
    func isShowing(pageID id: UUID) -> Bool {
        if usesTabs {
            return [homePath, calendarPath, projectsPath, jotPath].contains { $0.contains(.page(id)) }
        }
        return selection == .page(id)
    }

    func leave(pageIDs ids: Set<UUID>) {
        let isGone: (Route) -> Bool = { route in
            switch route {
            case .page(let id), .folder(let id): ids.contains(id)
            default: false
            }
        }
        if let index = homePath.firstIndex(where: isGone) { homePath.removeSubrange(index...) }
        if let index = calendarPath.firstIndex(where: isGone) { calendarPath.removeSubrange(index...) }
        if let index = projectsPath.firstIndex(where: isGone) { projectsPath.removeSubrange(index...) }
        if let index = jotPath.firstIndex(where: isGone) { jotPath.removeSubrange(index...) }
        backStack.removeAll(where: isGoneItem(ids))
        forwardStack.removeAll(where: isGoneItem(ids))
        if let selected = selectedPageID, ids.contains(selected) {
            selection = .home
        }
        if case .folder(let id) = selection, ids.contains(id) { selection = .library }
    }

    private func isGoneItem(_ ids: Set<UUID>) -> (SidebarItem) -> Bool {
        { item in
            switch item {
            case .page(let id), .folder(let id): ids.contains(id)
            default: false
            }
        }
    }

    /// The page in front of the person, which Jot treats as "this page".
    var visiblePageID: UUID? {
        if usesTabs {
            switch currentPath.last {
            case .page(let id), .folder(let id): return id
            default: return nil
            }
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
            case .calendar: calendarPath
            case .projects: projectsPath
            case .jot: jotPath
            case .create: []
            }
        }
        set {
            switch tab {
            case .home: homePath = newValue
            case .calendar: calendarPath = newValue
            case .projects: projectsPath = newValue
            case .jot: jotPath = newValue
            case .create: break
            }
        }
    }
}
