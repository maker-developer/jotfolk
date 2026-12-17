import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Home: the greeting under the large title, a glance at today, the recent pages and the
/// favorites, in the same quiet style as Pages, Today and the assistant's drawer.
///
/// - Today: the day's progress and the next few tasks, to check off right here; its title goes
///   to Today.
/// - Recent: each page as a small sheet of paper, the page in miniature; the page grows out of
///   its sheet when opened. The title goes to Pages (iPhone).
/// - Favorites: rows, as in Pages.
///
/// A long press on any page shows it first, with the same menu as Pages. On iPad and Mac a
/// glass jot field sits under the greeting and the assistant opens beside it; on iPhone it has
/// its own tab. New pages start from + (the tab bar's on iPhone, the toolbar's on iPad and Mac).
struct HomeView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }, sort: \Page.updatedAt, order: .reverse)
    private var pages: [Page]

    @State private var jotText = ""
    @FocusState private var isJotFocused: Bool
    @State private var showsNotifications = false
    @State private var showsAccount = false
    @AppStorage("account.name") private var accountName = ""
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" && $0.isChecked == false })
    private var openTodos: [Block]
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" })
    private var todos: [Block]
    @State private var today = DueDay.today()
    /// Tasks checked here, which stay crossed out until Home is left, so the check is seen.
    @State private var justDone: Set<UUID> = []
    @State private var renaming: Page?
    @State private var renameDraft = ""
    @State private var moving: Page?

    private var documents: [Page] {
        pages.filter { $0.kind != .row }
    }

    private var recents: [Page] {
        Array(documents.prefix(10))
    }

    private var favorites: [Page] {
        documents.filter(\.isFavorite).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// The large title's own margin: 16 points on iPhone, 20 on iPad and Mac.
    private var sideMargin: CGFloat {
        #if os(iOS)
        sizeClass == .regular ? Theme.Space.l + Theme.Space.xs : Theme.Space.l
        #else
        Theme.Space.l + Theme.Space.xs
        #endif
    }

    var body: some View {
        let glance = glance
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                #if os(iOS)
                // The greeting under the title, at the size of everything else on the screen.
                ScreenSubtitle(Text(verbatim: HomeGreeting.line(name: accountName)))
                    .padding(.top, -Theme.Space.m - Theme.Space.xxs)
                    .padding(.bottom, -Theme.Space.s)
                #endif
                if !appModel.usesTabs {
                    jotField
                        .jfArrival(0)
                }

                if documents.isEmpty {
                    emptyState
                }

                if glance.total > 0 || !glance.items.isEmpty {
                    todaySection(glance)
                }
                if !recents.isEmpty {
                    recentSection
                }
                if !favorites.isEmpty {
                    favoritesSection
                }
            }
            .frame(maxWidth: Theme.readingWidth, alignment: .leading)
            .padding(.horizontal, sideMargin)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxxl)
            // Starts under the large title on every width, instead of centering on iPad.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .pullToSync()
        .scrollIndicators(.hidden)
        .background(Theme.page)
        .navigationTitle("Home")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        #if os(macOS)
        // The greeting in the window's subtitle; on iPhone and iPad it opens the page.
        .navigationSubtitle(Text(verbatim: HomeGreeting.line(name: accountName)))
        #endif
        .toolbar {
            // iPhone: the account at the top left. iPad and Mac keep it at the foot of the sidebar.
            if appModel.usesTabs {
                ToolbarItem(placement: .navigation) {
                    Button {
                        showsAccount = true
                    } label: {
                        AccountAvatar(name: accountName, size: 28)
                    }
                    .accessibilityLabel(Text("Account"))
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                // The bell swings when tapped; something new lays a drop of paint beside it.
                InkBellButton(hasNews: NotificationBadge.count(todos: openTodos) > 0) {
                    showsNotifications = true
                }
                .accessibilityLabel(Text("Notifications"))
                .accessibilityValue(Text("\(NotificationBadge.count(todos: openTodos))"))
                // On iPhone the + lives in the tab bar; iPad and Mac keep it here.
                if !appModel.usesTabs {
                    InkPlusButton(title: "New Page") {
                        appModel.newPageRequest += 1
                    }
                }
            }
        }
        .sheet(isPresented: $showsNotifications) {
            NotificationsView().presentationBackground(Theme.page)
        }
        #if DEBUG
        // Screenshots: `-homeSheet account|notifications` opens that sheet.
        .onAppear {
            let arguments = ProcessInfo.processInfo.arguments
            guard let index = arguments.firstIndex(of: "-homeSheet"), index + 1 < arguments.count else { return }
            switch arguments[index + 1] {
            case "account": showsAccount = true
            case "notifications": showsNotifications = true
            default: break
            }
        }
        #endif
        .sheet(isPresented: $showsAccount) {
            AccountView().presentationBackground(Theme.page)
        }
        .alert("Rename Page", isPresented: isRenaming) {
            TextField("Untitled", text: $renameDraft)
            Button("Rename") {
                if let renaming { repository.rename(renaming, to: renameDraft) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .sheet(item: $moving) { page in
            MovePageSheet(page: page)
        }
        .onAppear { today = .today() }
        .onDisappear { justDone = [] }
        .onChange(of: scenePhase) {
            if scenePhase == .active { today = .today() }
        }
        // Opening a page from a sheet closes it, so the page is in front.
        .onChange(of: appModel.homePath) {
            showsNotifications = false
            showsAccount = false
        }
        .onChange(of: appModel.selection) {
            showsNotifications = false
            showsAccount = false
        }
    }

    // MARK: - Jot

    private var jotField: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: "square.and.pencil")
                .font(.body)
                .foregroundStyle(Theme.graphite)
            TextField("Jot something down…", text: $jotText)
                .textFieldStyle(.plain)
                .focused($isJotFocused)
                .onSubmit(jot)
                .submitLabel(.done)
            if !jotText.isEmpty {
                Button(action: jot) {
                    Image(systemName: "arrow.up.circle")
                        .font(.title3)
                }
                .buttonStyle(.pressable)
                .foregroundStyle(Theme.accent)
                .accessibilityLabel(Text("Save"))
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .frame(height: 48)
        .glassEffect(.regular.interactive(), in: .capsule)
        .animation(Theme.Motion.quick, value: jotText.isEmpty)
    }

    private func jot() {
        withAnimation {
            Jot.create(from: jotText, in: modelContext)
        }
        jotText = ""
    }

    // MARK: - Today

    struct GlanceItem: Identifiable {
        let block: Block
        let page: Page
        let due: DueDay
        var id: UUID { block.uuid }
    }

    /// Late and today's open tasks (and those just checked here), the first three of them, how
    /// many more there are, and how many of today's are done.
    private var glance: (items: [GlanceItem], more: Int, done: Int, total: Int) {
        var shown: [GlanceItem] = []
        var done = 0
        var total = 0
        for block in todos {
            guard let page = block.page, page.trashedAt == nil, let due = block.dueDay else { continue }
            if due == today {
                total += 1
                if block.isChecked { done += 1 }
            }
            guard due <= today else { continue }
            if !block.isChecked || justDone.contains(block.uuid) {
                shown.append(GlanceItem(block: block, page: page, due: due))
            }
        }
        // The same order as Today: late first, then by page and place on it.
        shown.sort { a, b in
            (a.due, a.page.displayTitle, a.block.sortKey) < (b.due, b.page.displayTitle, b.block.sortKey)
        }
        let limit = 3
        return (Array(shown.prefix(limit)), max(0, shown.count - limit), done, total)
    }

    private func todaySection(_ glance: (items: [GlanceItem], more: Int, done: Int, total: Int)) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HomeSectionTitle("Today", action: { appModel.go(to: .today) }) {
                if glance.total > 0 {
                    DayTally(done: glance.done, total: glance.total)
                }
            }
            .jfArrival(1)
            if glance.items.isEmpty {
                Text("All done for today")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .padding(.vertical, Theme.Space.s)
                    .jfArrival(2)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(glance.items.enumerated()), id: \.element.id) { index, item in
                        glanceRow(item)
                            .jfArrival(2 + index)
                    }
                }
                if glance.more > 0 {
                    Button { appModel.go(to: .today) } label: {
                        Text("\(glance.more) more in Today")
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                            .padding(.leading, TodayRowMetrics.lead + Theme.Space.m)
                            .padding(.vertical, Theme.Space.xs)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .jfArrival(5)
                }
            }
        }
        .animation(Theme.Motion.standard, value: glance.items.map(\.id))
    }

    private func glanceRow(_ item: GlanceItem) -> some View {
        TodayTaskRow(
            block: item.block,
            page: item.page,
            due: item.due,
            today: today,
            showsDay: item.due < today,
            toggle: { toggle(item.block) }
        )
        .padding(.vertical, Theme.Space.s)
        .onTapGesture { appModel.open(item.page) }
        .contextMenu {
            Button { toggle(item.block) } label: {
                if item.block.isChecked {
                    Label("Mark as not done", systemImage: "arrow.uturn.backward")
                } else {
                    Label("Mark as done", systemImage: "checkmark")
                }
            }
            Divider()
            Button { appModel.open(item.page) } label: { Label("Open", systemImage: "doc.text") }
        } preview: {
            TaskPeek(block: item.block, page: item.page, due: item.due, today: today)
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func toggle(_ block: Block) {
        let wasOpen = DayProgress.isOpenToday(block, today: today)
        if !block.isChecked { justDone.insert(block.uuid) }
        withAnimation { repository.toggleDone(block, today: today) }
        DayProgress.didToggle(block, wasOpenToday: wasOpen, today: today)
        if block.reminderTime != nil { ReminderScheduler.shared.refreshSoon() }
    }

    // MARK: - Recent and favorites

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            // iPad and Mac show every page in the sidebar already.
            HomeSectionTitle("Recent", action: appModel.usesTabs ? { appModel.tab = .pages } : nil)
                .jfArrival(4)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Theme.Space.m + Theme.Space.xxs) {
                    ForEach(Array(recents.enumerated()), id: \.element.id) { index, page in
                        let sheet = "recent-\(page.uuid)"
                        Button {
                            open(page, from: sheet)
                        } label: {
                            HomePageThumb(page: page, zoomID: sheet)
                        }
                        .buttonStyle(.pressableCard)
                        .contextMenu { PageMenuItems(page: page, actions: actions) } preview: { PagePeek(page: page) }
                        .jfArrival(5 + index, rise: 14)
                    }
                }
                .padding(.vertical, Theme.Space.xs)
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    /// Favorites as rows, like Pages and the drawer: each page's icon on paper and its title.
    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HomeSectionTitle("Favorites")
                .jfArrival(6)
            VStack(spacing: 0) {
                ForEach(Array(favorites.enumerated()), id: \.element.id) { index, page in
                    let row = "favorite-\(page.uuid)"
                    Button {
                        open(page, from: row)
                    } label: {
                        PagesRow(page: page, line: .none)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.pressable)
                    .pageZoomSource(row)
                    .contextMenu { PageMenuItems(page: page, actions: actions) } preview: { PagePeek(page: page) }
                    .jfArrival(7 + index)
                }
            }
        }
    }

    /// Opens a page; on iPhone it grows out of the sheet or row it was opened from.
    private func open(_ page: Page, from source: String) {
        appModel.zoomSource = PageZoomSource(id: source, page: page.uuid)
        appModel.open(page)
    }

    /// Before the first page: a pile of books in ink and watercolor, and a quiet button that starts one.
    private var emptyState: some View {
        VStack(spacing: Theme.Space.s) {
            EmptyHomeInk(width: 240)
                .padding(.bottom, Theme.Space.xs)
            Text("Nothing here yet")
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
            Text("Start with a new page.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            Button {
                appModel.newPageRequest += 1
            } label: {
                Text("New Page")
                    .font(.jfBody.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Theme.Space.l + Theme.Space.xs)
                    .frame(height: Theme.Control.touch)
                    .background(Theme.paper, in: .capsule)
            }
            .buttonStyle(.pressable)
            .padding(.top, Theme.Space.m)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.xl)
        .jfArrival(2)
    }

    // MARK: - Page actions

    private var repository: PageRepository { PageRepository(context: modelContext) }

    /// The same menu as Pages: new subpage, rename, favorite, duplicate, move and trash.
    private var actions: PageActions {
        PageActions(
            newSubpage: { parent in
                let page = repository.createPage(parent: parent)
                appModel.expandedPages.insert(parent.uuid)
                appModel.open(page)
            },
            rename: { page in
                renameDraft = page.title
                renaming = page
            },
            toggleFavorite: { page in
                withAnimation(Theme.Motion.quick) { repository.setFavorite(page, !page.isFavorite) }
            },
            move: { moving = $0 },
            duplicate: { page in
                let copy = repository.duplicate(page, title: String(localized: "\(page.displayTitle) (copy)"))
                appModel.open(copy)
            },
            trash: { page in
                appModel.leave(pageIDs: page.subtreeIDs)
                Sounds.delete()
                withAnimation { repository.trash(page) }
            }
        )
    }

    private var isRenaming: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }
}

/// A small gray section title.
struct SectionLabel: View {
    private let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .jfText(.sectionLabel)
            .foregroundStyle(Theme.graphite)
    }
}

/// A page as a quiet list line: icon, title, chevron.
struct PageLine: View {
    let page: Page

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            PageGlyph(page: page, size: Theme.Icon.m)
                .foregroundStyle(Theme.graphite)
                .frame(width: Theme.Icon.m)
            Text(page.displayTitle)
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.graphite.opacity(0.5))
        }
        .padding(.vertical, Theme.Space.m)
        .contentShape(.rect)
    }
}
