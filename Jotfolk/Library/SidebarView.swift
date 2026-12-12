import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// The sidebar: home, favorites, the page tree and the trash.
struct SidebarView: View {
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

    var body: some View {
        @Bindable var appModel = appModel
        List(selection: $appModel.selection) {
            if searchText.isEmpty {
                Section {
                    Label {
                        Text("Home")
                    } icon: {
                        GlyphIcon(.home, size: 18).foregroundStyle(Theme.graphite)
                    }
                    .tag(SidebarItem.home)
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

                Section {
                    Label {
                        Text("Trash")
                    } icon: {
                        GlyphIcon(.trash, size: 18).foregroundStyle(Theme.graphite)
                    }
                    .tag(SidebarItem.trash)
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
        .listStyle(.sidebar)
        .searchable(text: $searchText, placement: .sidebar, prompt: Text("Search"))
        .navigationTitle("Jotfolk")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    createPage(parent: nil)
                } label: {
                    Label("New Page", glyph: .plus)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            StorageStatus()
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
        if let selected = appModel.selectedPageID, let selectedPage = repository.page(with: selected), page.contains(selectedPage) {
            appModel.selection = .home
        }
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
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.s)
    }
}
