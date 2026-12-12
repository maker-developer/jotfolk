import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// Tabs on iPhone; sidebar plus detail on iPad and Mac.
struct RootView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var celebration: UUID?

    private var usesTabs: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            #if os(iOS)
            if usesTabs {
                AppTabs()
            } else {
                AppSplitView()
            }
            #else
            AppSplitView()
            #endif
        }
        .tint(Theme.accent)
        .overlay {
            if let celebration {
                DayDoneCelebration()
                    .id(celebration)
                    .transition(.opacity)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .jotDayDone)) { _ in
            let id = UUID()
            withAnimation(.smooth(duration: 0.3)) { celebration = id }
            Task {
                try? await Task.sleep(for: .seconds(3.4))
                if celebration == id { withAnimation(.smooth(duration: 0.4)) { celebration = nil } }
            }
        }
        .onAppear {
            appModel.usesTabs = usesTabs
            openPendingPage()
        }
        .onChange(of: usesTabs) { appModel.usesTabs = usesTabs }
        .onChange(of: appModel.pendingPageID) { openPendingPage() }
        .onChange(of: appModel.newPageRequest) {
            let page = PageRepository(context: modelContext).createPage()
            appModel.open(page)
        }
    }

    /// Opens the page of a tapped reminder, once the layout (tabs or sidebar) is known.
    private func openPendingPage() {
        guard let id = appModel.pendingPageID else { return }
        appModel.pendingPageID = nil
        guard let page = PageRepository(context: modelContext).page(with: id), !page.isTrashed else { return }
        appModel.open(page)
    }
}

// MARK: - iPad and Mac

/// Sidebar with the page tree; the detail column follows the selection.
private struct AppSplitView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        @Bindable var appModel = appModel
        NavigationSplitView {
            SidebarView(mode: .sidebar)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 340)
        } detail: {
            NavigationStack {
                switch appModel.selection {
                case .home, nil:
                    HomeView()
                case .today:
                    TodayView()
                case .marketplace:
                    MarketplaceView()
                case .trash:
                    TrashView()
                case .page(let id):
                    PageDetail(id: id)
                        .id(id)
                }
            }
            .inspector(isPresented: $appModel.isAssistantPresented) {
                AssistantPanel(pageID: appModel.visiblePageID)
                    .inspectorColumnWidth(min: 300, ideal: 360, max: 480)
            }
        }
    }
}

// MARK: - iPhone

#if os(iOS)
/// Home, Today, Pages and Search, each with its own stack. Above the tab bar sits "Ask Jot",
/// the way into the assistant; new pages start from + at the top.
private struct AppTabs: View {
    @Environment(AppModel.self) private var appModel
    @State private var assistantDetent = PresentationDetent.large

    var body: some View {
        @Bindable var appModel = appModel
        TabView(selection: $appModel.tab) {
            Tab(value: AppTab.home) {
                NavigationStack(path: $appModel.homePath) {
                    HomeView().withRoutes()
                }
            } label: {
                Label { Text("Home") } icon: { Glyph.home.image(size: 24) }
            }

            Tab(value: AppTab.today) {
                NavigationStack(path: $appModel.todayPath) {
                    TodayView().withRoutes()
                }
            } label: {
                Label { Text("Today") } icon: { Glyph.calendarCheck.image(size: 24) }
            }

            Tab(value: AppTab.pages) {
                NavigationStack(path: $appModel.pagesPath) {
                    SidebarView(mode: .tab).withRoutes()
                }
            } label: {
                Label { Text("Pages") } icon: { Glyph.fileText.image(size: 24) }
            }

            Tab(value: AppTab.marketplace) {
                NavigationStack {
                    MarketplaceView()
                }
            } label: {
                Label { Text("Marketplace") } icon: { Glyph.store.image(size: 24) }
            }

            Tab(value: AppTab.search, role: .search) {
                NavigationStack(path: $appModel.searchPath) {
                    SearchView().withRoutes()
                }
            } label: {
                Label { Text("Search") } icon: { Glyph.searchSoft.image(size: 24) }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .askJotAccessory(isEnabled: isAtTabRoot) {
            Button {
                appModel.isAssistantPresented = true
            } label: {
                HStack(spacing: Theme.Space.s) {
                    JotCat(mood: jotMood, size: 22)
                    Text("Ask Jot")
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.graphite)
                .padding(.horizontal, Theme.Space.l)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $appModel.isAssistantPresented) {
            AssistantPanel(pageID: appModel.visiblePageID)
                .presentationDetents([.medium, .large], selection: $assistantDetent)
                .presentationBackground(Theme.page)
                .presentationDragIndicator(.visible)
        }
    }

    /// The cat in the bar naps until there is a key and looks busy while Jot works.
    private var jotMood: JotCat.Mood {
        if appModel.assistant.isThinking { return .thinking }
        return appModel.assistant.hasKey ? .idle : .sleeping
    }

    /// True when the selected tab shows its root screen, not a page pushed on top of it.
    private var isAtTabRoot: Bool {
        switch appModel.tab {
        case .home: appModel.homePath.isEmpty
        case .today: appModel.todayPath.isEmpty
        case .pages: appModel.pagesPath.isEmpty
        case .search: appModel.searchPath.isEmpty
        case .marketplace: false
        }
    }
}

private extension View {
    /// The Ask Jot bar above the tab bar, shown only while `isEnabled` is true.
    ///
    /// Since iOS 26.1 the plain accessory stays visible even when its content is empty, so
    /// hiding it needs the `isEnabled:` variant. On older systems the bar is always shown.
    @ViewBuilder
    func askJotAccessory<Content: View>(
        isEnabled: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        if #available(iOS 26.2, *) {
            tabViewBottomAccessory(isEnabled: isEnabled, content: content)
        } else {
            tabViewBottomAccessory(content: content)
        }
    }
}
#endif

extension View {
    /// The screens a tab's navigation stack can push.
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .page(let id):
                PageDetail(id: id)
                    .glyphBackButton()
            case .trash:
                TrashView()
                    .glyphBackButton()
            }
        }
    }
}

/// Looks up a page and shows it, or an empty state if it no longer exists.
struct PageDetail: View {
    @Query private var matches: [Page]

    init(id: UUID) {
        _matches = Query(filter: #Predicate<Page> { $0.uuid == id })
    }

    var body: some View {
        if let page = matches.first, page.trashedAt == nil {
            PageView(page: page)
        } else {
            ContentUnavailableView {
                Label {
                    Text("Page not found")
                } icon: {
                    GlyphIcon(.file, size: 32)
                }
            } description: {
                Text("It may have been moved to the trash.")
            }
            .foregroundStyle(Theme.graphite)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.page)
        }
    }
}
