import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Home: a greeting, how today is going (it leads to Today), the page last worked on, tiles to
/// start something new, recent pages and favorites. On iPad and Mac a glass jot field sits under
/// the greeting and ✦ opens Jot beside it; on iPhone Jot has its own tab and new pages also
/// start from +.
struct HomeView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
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
    @Environment(MarketplaceStore.self) private var store
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" && $0.isChecked == false })
    private var openTodos: [Block]
    /// Every to-do, done or not, for the line about today.
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" })
    private var todos: [Block]

    private var documents: [Page] {
        pages.filter { $0.kind != .row }
    }

    /// The page last worked on, shown large.
    private var current: Page? {
        documents.first
    }

    /// The pages edited before it, as small cards.
    private var recents: [Page] {
        Array(documents.dropFirst().prefix(10))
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
        let day = HomeDay(todos: todos)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                // The greeting reads as the title's subtitle; Today shows the date.
                Text(verbatim: HomeGreeting.line(name: accountName))
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .padding(.top, -Theme.Space.s)
                    .padding(.bottom, -Theme.Space.m)
                    .jfArrival(0)

                if !appModel.usesTabs {
                    jotField
                        .jfArrival(1)
                }

                if day.total > 0 {
                    HomeTodayLink(day: day, action: showToday)
                        .jfArrival(1)
                }

                if let current {
                    continueSection(current)
                } else {
                    emptyState
                }

                startSection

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
                Button {
                    showsNotifications = true
                } label: {
                    GlyphIcon(.bellClassic, size: Theme.Icon.l, weight: GlyphStroke.bar)
                            .overlay(alignment: .topTrailing) {
                                if NotificationBadge.count(todos: openTodos, store: store) > 0 {
                                    Circle().fill(Theme.overdue)
                                        .frame(width: 8, height: 8)
                                        .offset(x: 2, y: -1)
                                }
                            }
                }
                .accessibilityLabel(Text("Notifications"))
                .accessibilityValue(Text("\(NotificationBadge.count(todos: openTodos, store: store))"))
                Button {
                    appModel.newPageRequest += 1
                } label: {
                    Label("New Page", glyph: .plus, weight: GlyphStroke.bar)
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
            GlyphIcon(.pencil, size: Theme.Icon.m)
                .foregroundStyle(Theme.graphite)
            TextField("Jot something down…", text: $jotText)
                .textFieldStyle(.plain)
                .focused($isJotFocused)
                .onSubmit(jot)
                .submitLabel(.done)
            if !jotText.isEmpty {
                Button(action: jot) {
                    GlyphIcon(.arrowRight, size: Theme.Icon.m)
                }
                .buttonStyle(.pressable)
                .foregroundStyle(Theme.accent)
                .accessibilityLabel(Text("Jot"))
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .frame(height: 48)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func jot() {
        withAnimation {
            Jot.create(from: jotText, in: modelContext)
        }
        jotText = ""
    }

    // MARK: - Sections

    private func continueSection(_ page: Page) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionLabel("Pick Up Where You Left Off")
                .jfArrival(2)
            let card = "continue-\(page.uuid)"
            Button {
                open(page, from: card)
            } label: {
                ContinueCard(page: page)
            }
            .buttonStyle(.pressableCard)
            .pageZoomSource(card)
            .jfArrival(3, rise: 14)
        }
    }

    private var startSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionLabel("Start Something")
                .jfArrival(4)
            HStack(spacing: Theme.Space.s) {
                ForEach(Array(HomeStart.allCases.enumerated()), id: \.element) { index, start in
                    let tile = "start-\(start.rawValue)"
                    Button {
                        begin(start, from: tile)
                    } label: {
                        HomeStartTile(start: start)
                    }
                    .buttonStyle(.pressableCard)
                    .pageZoomSource(tile)
                    .jfArrival(5 + index)
                }
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel("Recent")
                Spacer(minLength: Theme.Space.s)
                // iPad and Mac show every page in the sidebar already.
                if appModel.usesTabs {
                    Button("See All") { appModel.tab = .pages }
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.pressable)
                }
            }
            .jfArrival(8)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Space.m) {
                    ForEach(Array(recents.enumerated()), id: \.element.id) { index, page in
                        let card = "recent-\(page.uuid)"
                        Button {
                            open(page, from: card)
                        } label: {
                            HomePageCard(page: page)
                        }
                        .buttonStyle(.pressableCard)
                        .pageZoomSource(card)
                        .jfArrival(9 + index, rise: 14)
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

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionLabel("Favorites")
                .jfArrival(12)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
                ForEach(Array(favorites.enumerated()), id: \.element.id) { index, page in
                    let tile = "favorite-\(page.uuid)"
                    Button {
                        open(page, from: tile)
                    } label: {
                        HomeFavoriteTile(page: page)
                    }
                    .buttonStyle(.pressableCard)
                    .pageZoomSource(tile)
                    .jfArrival(13 + index)
                }
            }
        }
    }

    /// Opens a page; on iPhone it grows out of the card or tile it was opened from.
    private func open(_ page: Page, from source: String) {
        appModel.zoomSource = PageZoomSource(id: source, page: page.uuid)
        appModel.open(page)
    }

    /// Starts a new page of the tile's kind and opens it, growing out of the tile.
    private func begin(_ start: HomeStart, from source: String) {
        let repository = PageRepository(context: modelContext)
        let page: Page
        switch start {
        case .page:
            page = repository.createPage()
        case .list:
            page = repository.createPage()
            repository.appendBlock(to: page, type: .todo)
        case .drawing:
            page = repository.createPage()
            repository.insertCanvas(in: page, after: nil)
        case .table:
            page = repository.createDatabase(parent: nil, names: .localized)
        }
        open(page, from: source)
    }

    /// The Today tab on iPhone, Today in the sidebar on iPad and Mac.
    private func showToday() {
        if appModel.usesTabs {
            appModel.tab = .today
        } else {
            appModel.selection = .today
        }
    }

    /// Before the first page: a short note above the tiles that start one.
    private var emptyState: some View {
        VStack(spacing: Theme.Space.s) {
            InkGlyph(.notebookPen, size: Theme.Icon.empty)
                .foregroundStyle(Theme.graphite)
                .padding(.bottom, Theme.Space.xs)
            Text("Nothing here yet")
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
            Text("Start with a new page.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.xl)
        .jfArrival(2)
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
            PageIconView(page.icon, size: Theme.Icon.m)
                .foregroundStyle(Theme.graphite)
                .frame(width: Theme.Icon.m)
            Text(page.displayTitle)
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer(minLength: Theme.Space.s)
            GlyphIcon(.chevronRight, size: Theme.Icon.xs)
                .foregroundStyle(Theme.graphite.opacity(0.5))
        }
        .padding(.vertical, Theme.Space.m)
        .contentShape(.rect)
    }
}
