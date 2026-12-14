import SwiftUI
import SwiftData
import JotfolkCore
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
            withAnimation(Theme.Motion.standard) { celebration = id }
            Task {
                try? await Task.sleep(for: .seconds(3.4))
                if celebration == id { withAnimation(Theme.Motion.gentle) { celebration = nil } }
            }
        }
        .onAppear {
            appModel.usesTabs = usesTabs
            openPendingPage()
            #if DEBUG
            // For screenshots from the command line: `-openJot` opens Jot, `-openJot 1` also opens
            // its newest saved conversation.
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-openJot") {
                let assistant = appModel.assistant
                switch index + 1 < arguments.count ? arguments[index + 1] : "" {
                case "1":
                    if let id = assistant.conversations.first?.id { assistant.openConversation(id) }
                case "new":
                    assistant.startNewConversation()
                case "choice":
                    assistant.debugShow(.question(AssistantQuestion(style: .choice, prompt: "¿Cómo quieres repasar hoy?",
                                                                    options: ["Preguntas tipo test", "Tarjetas", "Resumen corto"])))
                case "quiz":
                    assistant.debugShow(.quiz(StudyQuiz(title: "Ciclo cardíaco", questions: [
                        .init(id: 1, kind: .multipleChoice, prompt: "¿Qué produce el primer ruido cardíaco (R1)?",
                              options: ["El cierre de las semilunares", "El cierre de mitral y tricúspide", "El llenado rápido"],
                              answer: "El cierre de mitral y tricúspide", explanation: "R1 marca el inicio de la sístole."),
                        .init(id: 2, kind: .trueFalse, prompt: "Un ciclo dura unos 0,8 s a 75 lpm.", answer: "true"),
                    ])))
                default:
                    break
                }
                appModel.isAssistantPresented = true
            }
            // `-tab today|pages|marketplace|search` and `-openPage <title>`: any screen, for
            // screenshots of the whole app.
            if let index = arguments.firstIndex(of: "-tab"), index + 1 < arguments.count {
                switch arguments[index + 1] {
                case "today": appModel.tab = .today
                case "pages": appModel.tab = .pages
                case "marketplace" where Features.marketplace: appModel.tab = .marketplace
                case "search": appModel.tab = .search
                default: break
                }
            }
            if let index = arguments.firstIndex(of: "-openPage"), index + 1 < arguments.count {
                let title = arguments[index + 1]
                if let page = PageRepository(context: modelContext).livePages().first(where: { $0.title == title }) {
                    appModel.open(page)
                }
            }
            // `-markdownDemo`: a page written as Markdown, converted three seconds later.
            if arguments.contains("-markdownDemo") {
                let repository = PageRepository(context: modelContext)
                let page = repository.createPage(title: "Plexo braquial · demo")
                repository.appendBlock(to: page, text: "## Raíces y troncos\n\n- **Raíces (C5–T1)**: uniones medulares.\n- **Troncos**: superior (C5–C6), medio (C7), inferior (C8–T1).\n## Nombres y funciones\n- **Radial**: extensores; lesión → ==mano caída==.")
                appModel.open(page)
                Task {
                    try? await Task.sleep(for: .seconds(3))
                    withAnimation(Theme.Motion.quick) { repository.convertMarkdown(in: page) }
                }
            }
            #endif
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
    @State private var columns: NavigationSplitViewVisibility = .automatic

    var body: some View {
        @Bindable var appModel = appModel
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(mode: .sidebar)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 340)
                // Its own toggle (below) has the Glyphfolk icon.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            NavigationStack {
                Group {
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
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        Button {
                            withAnimation {
                                columns = columns == .detailOnly ? .all : .detailOnly
                            }
                        } label: {
                            Glyph.sidebar.image(size: Theme.Icon.l)
                        }
                        .tint(Theme.ink)
                        .accessibilityLabel(columns == .detailOnly ? Text("Show Sidebar") : Text("Hide Sidebar"))
                    }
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
    @Namespace private var homeZoom

    var body: some View {
        @Bindable var appModel = appModel
        TabView(selection: $appModel.tab) {
            Tab(value: AppTab.home) {
                NavigationStack(path: $appModel.homePath) {
                    HomeView().withRoutes()
                }
                .environment(\.pageZoom, homeZoom)
            } label: {
                Label { Text("Home") } icon: { Glyph.home.image(size: Theme.Icon.l) }
            }

            Tab(value: AppTab.today) {
                NavigationStack(path: $appModel.todayPath) {
                    TodayView().withRoutes()
                }
            } label: {
                Label { Text("Today") } icon: { Glyph.calendarCheck.image(size: Theme.Icon.l) }
            }

            Tab(value: AppTab.pages) {
                NavigationStack(path: $appModel.pagesPath) {
                    SidebarView(mode: .tab).withRoutes()
                }
            } label: {
                Label { Text("Pages") } icon: { Glyph.fileText.image(size: Theme.Icon.l) }
            }

            if Features.marketplace {
                Tab(value: AppTab.marketplace) {
                    NavigationStack {
                        MarketplaceView()
                    }
                } label: {
                    Label { Text("Marketplace") } icon: { Glyph.store.image(size: Theme.Icon.l) }
                }
            }

            Tab(value: AppTab.search, role: .search) {
                NavigationStack(path: $appModel.searchPath) {
                    SearchView().withRoutes()
                }
            } label: {
                Label { Text("Search") } icon: { Glyph.searchSoft.image(size: Theme.Icon.l) }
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
            .buttonStyle(.pressable)
        }
        .sheet(isPresented: $appModel.isAssistantPresented) {
            AssistantPanel(pageID: appModel.visiblePageID)
                // One size: a single swipe down (on Jot, or at the top of the conversation) closes it,
                // instead of first dropping to half height and needing a second swipe.
                .presentationDetents([.large])
                .presentationBackground(Theme.page)
                .presentationDragIndicator(.hidden)
        }
    }

    /// The cat in the bar looks busy while Jot works.
    private var jotMood: JotCat.Mood {
        appModel.assistant.isThinking ? .thinking : .idle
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
                    .pageZoomDestination(id)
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
                    InkGlyph(.file, size: 32)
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
