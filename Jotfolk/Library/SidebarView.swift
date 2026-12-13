import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// The page library: favorites, the page tree and the trash.
///
/// As the iPad and Mac sidebar it also holds Home and search, and selecting a row changes the
/// detail column. As the iPhone Pages tab, selecting a row pushes it.
struct SidebarView: View {
    enum Mode {
        case sidebar
        case tab
    }

    var mode: Mode = .sidebar

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    @Query(filter: #Predicate<Page> { $0.parent == nil && $0.trashedAt == nil }, sort: \Page.sortKey)
    private var roots: [Page]

    @Query(filter: #Predicate<Page> { $0.isFavorite && $0.trashedAt == nil }, sort: \Page.title)
    private var favorites: [Page]

    @Query(filter: #Predicate<Page> { $0.trashedAt == nil })
    private var livePages: [Page]

    @State private var searchText = ""
    @State private var renaming: Page?
    @State private var renameDraft = ""
    @State private var moving: Page?
    @State private var showsNotionImport = false

    private var repository: PageRepository { PageRepository(context: modelContext) }

    private var rootPages: [Page] {
        roots.filter { $0.kind != .row }.sorted(by: Page.siblingOrder)
    }

    private var searchResults: [Page] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return livePages
            .filter { $0.kind != .row }
            .filter { $0.title.localizedStandardContains(query) || $0.plainTextCache.localizedStandardContains(query) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// The sidebar selects; the tab pushes and never keeps a selection.
    private var selection: Binding<SidebarItem?> {
        switch mode {
        case .sidebar:
            Binding(get: { appModel.selection }, set: { appModel.selection = $0 })
        case .tab:
            Binding(get: { nil }, set: { item in
                switch item {
                case .page(let id): appModel.show(.page(id))
                case .trash: appModel.show(.trash)
                case .home, .today, .marketplace, nil: break
                }
            })
        }
    }

    var body: some View {
        switch mode {
        case .sidebar:
            list
                .listStyle(.sidebar)
                .searchable(text: $searchText, placement: .sidebar, prompt: Text("Search"))
                .navigationTitle("Jotfolk")
                .safeAreaInset(edge: .bottom) {
                    StorageStatus()
                }
        case .tab:
            list
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Theme.page)
                .navigationTitle("Pages")
        }
    }

    private var list: some View {
        List(selection: selection) {
            if searchText.isEmpty {
                if mode == .sidebar {
                    Section {
                        Label {
                            Text("Home")
                        } icon: {
                            GlyphIcon(.home, size: 18).foregroundStyle(Theme.graphite)
                        }
                        .tag(SidebarItem.home)
                        Label {
                            Text("Today")
                        } icon: {
                            GlyphIcon(.calendarCheck, size: 18).foregroundStyle(Theme.graphite)
                        }
                        .tag(SidebarItem.today)
                        Label {
                            Text("Marketplace")
                        } icon: {
                            GlyphIcon(.store, size: 18).foregroundStyle(Theme.graphite)
                        }
                        .tag(SidebarItem.marketplace)
                    }
                }

                if !favorites.isEmpty {
                    Section("Favorites") {
                        ForEach(favorites) { page in
                            PageRowLabel(page: page)
                                .tag(SidebarItem.page(page.uuid))
                                .contextMenu { PageMenuItems(page: page, actions: actions) }
                        }
                    }
                }

                Section {
                    PageTree(pages: rootPages, actions: actions)
                } header: {
                    HStack {
                        Text("Pages")
                        Spacer()
                        if mode == .sidebar {
                        Button {
                            createPage(parent: nil)
                        } label: {
                            GlyphIcon(.plus, size: 16)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.graphite)
                        .help(Text("New Page"))
                        .accessibilityLabel(Text("New Page"))
                        }
                    }
                }

                Section {
                    Label {
                        Text("Trash")
                    } icon: {
                        GlyphIcon(.trash, size: 18).foregroundStyle(Theme.graphite)
                    }
                    .tag(SidebarItem.trash)
                    Button { showsNotionImport = true } label: {
                        Label {
                            Text("Import from Notion")
                        } icon: {
                            GlyphIcon(.arrowDown, size: 18).foregroundStyle(Theme.graphite)
                        }
                    }
                    .foregroundStyle(Theme.ink)
                } footer: {
                    if mode == .tab {
                        StorageStatus(mode: .tab)
                            .padding(.top, Theme.Space.l)
                    }
                }
            } else {
                Section("Results") {
                    if searchResults.isEmpty {
                        Text("No results")
                            .foregroundStyle(Theme.graphite)
                    }
                    ForEach(searchResults) { page in
                        PageRowLabel(page: page, showsPath: true)
                            .tag(SidebarItem.page(page.uuid))
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showsNotionImport = true
                } label: {
                    Label("Import from Notion", glyph: .arrowDown)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    createPage(parent: nil)
                } label: {
                    Label("New Page", glyph: .plus)
                }
            }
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
        .sheet(isPresented: $showsNotionImport) { NotionImportSheet() }
    }

    // MARK: - Actions

    private var actions: PageActions {
        PageActions(
            newSubpage: { createPage(parent: $0) },
            rename: { page in
                renameDraft = page.title
                renaming = page
            },
            toggleFavorite: { repository.setFavorite($0, !$0.isFavorite) },
            move: { moving = $0 },
            trash: trash
        )
    }

    private var isRenaming: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    private func createPage(parent: Page?) {
        let page = repository.createPage(parent: parent)
        if let parent { appModel.expandedPages.insert(parent.uuid) }
        appModel.open(page)
    }

    private func trash(_ page: Page) {
        // Leave the page if it (or an ancestor of it) is being trashed.
        appModel.leave(pageIDs: page.subtreeIDs)
        Sounds.delete()
        withAnimation {
            repository.trash(page)
        }
    }
}

/// Callbacks for page rows, provided by the sidebar.
struct PageActions {
    var newSubpage: (Page) -> Void
    var rename: (Page) -> Void
    var toggleFavorite: (Page) -> Void
    var move: (Page) -> Void
    var trash: (Page) -> Void
}

/// The context-menu items for a page.
struct PageMenuItems: View {
    let page: Page
    let actions: PageActions

    var body: some View {
        Button { actions.newSubpage(page) } label: { Label("New Subpage", glyph: .plus) }
        Button { actions.rename(page) } label: { Label("Rename…", glyph: .pencil) }
        Button { actions.toggleFavorite(page) } label: {
            Label(page.isFavorite ? "Remove from Favorites" : "Add to Favorites", glyph: .star)
        }
        Button { actions.move(page) } label: { Label("Move To…", glyph: .arrowRight) }
        Divider()
        Button(role: .destructive) { actions.trash(page) } label: { Label("Move to Trash", glyph: .trash) }
    }
}

/// Where the data lives. Shows iCloud status once sync is turned on.
private struct StorageStatus: View {
    var mode: SidebarView.Mode = .sidebar

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Circle()
                .fill(Color(red: 0.19, green: 0.64, blue: 0.42))
                .frame(width: 7, height: 7)
            Text("Saved on this device")
                .font(.caption)
                .foregroundStyle(Theme.graphite)
            Spacer()
        }
        .padding(.horizontal, mode == .sidebar ? Theme.Space.l : 0)
        .padding(.vertical, Theme.Space.s)
    }
}
