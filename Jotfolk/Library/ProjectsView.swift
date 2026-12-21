import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Projects: every folder and page, on iPhone's tab and on iPad's sidebar place.
///
/// Two ways to see them, from the button in the bar: as folders, with the papers they hold
/// standing in them, the favorites on top and the loose pages after (`LibraryShelf`); or as a tree,
/// all at once, whose subpages hang from fine ink guides. The search field covers titles and text,
/// with the words found set in ink. The menu makes a folder, chooses several pages at once, orders
/// them and leads to the trash.
struct ProjectsView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    @Query(filter: #Predicate<Page> { $0.parent == nil && $0.trashedAt == nil }, sort: \Page.sortKey)
    private var roots: [Page]

    @Query(filter: #Predicate<Page> { $0.isFavorite && $0.trashedAt == nil }, sort: \Page.title)
    private var favorites: [Page]

    @Query(filter: #Predicate<Page> { $0.trashedAt == nil })
    private var livePages: [Page]

    @Query(filter: #Predicate<Page> { $0.trashedAt != nil })
    private var trashedPages: [Page]

    @AppStorage("pages.sort") private var sort: ProjectsSort = .manual

    @State private var searchText = ""
    @State private var desk = LibraryDesk()
    @AppStorage("pages.look") private var look: LibraryLook = .folders

    private var repository: PageRepository { PageRepository(context: modelContext) }

    /// The pages others shared with this account, shown apart from its own.
    private var sharedRoots: Set<UUID> { AccountSpaces.shared.current?.sync.sharedWithMeRoots ?? [] }

    private var rootPages: [Page] {
        let shared = sharedRoots
        return sort.sorted(roots.filter { $0.kind != .row && !shared.contains($0.uuid) })
    }

    private var sharedPages: [Page] {
        let shared = sharedRoots
        guard !shared.isEmpty else { return [] }
        return livePages.filter { shared.contains($0.uuid) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private var favoritePages: [Page] {
        favorites.filter { $0.kind != .row }
    }

    /// Every page of this account's own, for the count under the title.
    private var pageCount: Int {
        livePages.count { $0.kind != .row }
    }

    /// What the trash holds: pages thrown away, not the subpages that went with them.
    private var trashCount: Int {
        trashedPages.count { $0.kind != .row && $0.parent?.trashedAt == nil }
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespaces)
    }

    private var searchResults: [Page] {
        let query = query
        return livePages
            .filter { $0.kind != .row }
            .filter { $0.title.localizedStandardContains(query) || $0.plainTextCache.localizedStandardContains(query) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Rows push what they stand for; the tab never keeps a selection.
    private var selection: Binding<SidebarItem?> {
        Binding(get: { nil }, set: { item in
            switch item {
            case .page(let id): appModel.show(.page(id))
            case .folder(let id): appModel.show(.folder(id))
            case .trash: appModel.show(.trash)
            case .home, .calendar, .library, nil: break
            }
        })
    }

    var body: some View {
        Group {
            if query.isEmpty, look == .folders {
                shelves
            } else {
                List(selection: selection) {
                    if query.isEmpty {
                        library
                    } else {
                        results
                    }
                }
                // Pages as quiet rows straight on the white page, like Today and Jot's conversations.
                .listStyle(.plain)
                // Rows set their own heights, so the subtitle line can sit close under the title.
                .environment(\.defaultMinListRowHeight, 0)
                #if os(iOS)
                .listSectionSpacing(Theme.Space.s)
                #endif
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.page)
        .pullToSync()
        // Laid over the list, so the picture sits where the other tabs' do.
        .overlay {
            if query.isEmpty && rootPages.isEmpty && sharedPages.isEmpty {
                ProjectsEmptyState { createPage(parent: nil) }
            }
        }
        .navigationTitle("Projects")
        #if os(iOS)
        // The title small in the bar, with how many pages under it.
        .navigationBarTitleDisplayMode(.inline)
        .navigationSubtitle(Text("\(pageCount) pages"))
        // Titles and text of every page, always at hand under the title.
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: Text("Search pages"))
        #else
        .searchable(text: $searchText, prompt: Text("Search pages"))
        .navigationSubtitle(Text("\(pageCount) pages"))
        #endif
        .animation(Theme.Motion.standard, value: query.isEmpty)
        .animation(Theme.Motion.standard, value: look)
        .toolbar {
            if desk.chosen != nil {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { withAnimation(Theme.Motion.standard) { desk.chosen = nil } } }
            } else {
                // No + for pages here: the one in the tab bar opens Create.
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { look = look == .folders ? .tree : .folders } label: {
                        Label(look == .folders ? "Show as Tree" : "Show as Folders", glyph: look == .folders ? .indent : .grid)
                    }
                    menu
                }
            }
        }
        .tint(Theme.ink)
        .choosingBar(desk)
        .libraryDesk(desk)
        #if DEBUG
        // Screenshots: `-search <text>` fills the search field.
        .onAppear {
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-search"), index + 1 < arguments.count {
                searchText = arguments[index + 1]
            }
            // `-expandPages`: every page open, for the tree's guides.
            if arguments.contains("-expandPages") { look = .tree; setAllOpen(true) }
            // `-projects choose|folder|new|move`: choosing, a folder open, a new one, where to move.
            if let index = arguments.firstIndex(of: "-projects"), index + 1 < arguments.count, let first = rootPages.first(where: \.isFolder) {
                switch arguments[index + 1] {
                case "choose": desk.chosen = [first.uuid]
                case "folder": Task { appModel.openFolder(first) }
                case "new": desk.draft = FolderDraft()
                case "look": desk.draft = FolderDraft(page: first)
                case "move": desk.moving = [first]
                default: break
                }
            }
        }
        #endif
    }

    // MARK: - Folders

    private var shelves: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                if !favoritePages.isEmpty { FavoriteStrip(pages: favoritePages, desk: desk) }
                LibraryShelf(pages: rootPages, desk: desk)
                if !sharedPages.isEmpty { LibraryShelf(pages: sharedPages, desk: desk, pagesTitle: "Shared with Me") }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Tree

    @ViewBuilder
    private var library: some View {
        let rootPages = rootPages
        let sharedPages = sharedPages
        let favoritePages = favoritePages

        if !favoritePages.isEmpty {
            Section {
                // Rows like the rest, as the drawer shows its pinned conversations.
                ForEach(Array(favoritePages.enumerated()), id: \.element.id) { index, page in
                    ProjectsRow(page: page, line: .none)
                        .jfArrival(index)
                        .tag(SidebarItem.page(page.uuid))
                        .listRowBackground(Color.clear)
                        .listRowInsets(ProjectsRowMetrics.insets)
                        .listRowSeparator(.hidden)
                        .contextMenu { PageMenuItems(page: page, actions: actions) } preview: { PagePeek(page: page) }
                        .swipeActions(edge: .leading) {
                            Button { actions.toggleFavorite(page) } label: {
                                Label("Remove from Favorites", glyph: .starOff)
                            }
                            .tint(Theme.accent)
                        }
                }
            } header: {
                ProjectsSectionLabel("Favorites")
            }
            .listSectionSeparator(.hidden)
        }

        if !rootPages.isEmpty {
            Section {
                ProjectsTree(pages: rootPages, actions: actions, sort: sort, arrival: favoritePages.count)
            } header: {
                ProjectsSectionLabel("All Pages")
            }
            .listSectionSeparator(.hidden)
        }

        if !sharedPages.isEmpty {
            Section {
                ProjectsTree(pages: sharedPages, actions: actions, sort: sort, showsOwner: true)
            } header: {
                ProjectsSectionLabel("Shared with Me")
            }
            .listSectionSeparator(.hidden)
        }
    }

    // MARK: - Search

    @ViewBuilder
    private var results: some View {
        let found = searchResults
        let query = query
        Section {
            if found.isEmpty {
                // The same picture and words as the drawer's search.
                VStack(spacing: Theme.Space.xs) {
                    NoResultsInk(width: 180)
                        .padding(.bottom, Theme.Space.s)
                    Text("No results")
                        .font(.jfBody.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Text("Try other words.")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Space.xxl)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            ForEach(Array(found.prefix(60).enumerated()), id: \.element.id) { index, page in
                // Found in the title: where it lives. Found only in the text: the words around it.
                let inTitle = page.displayTitle.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                let line: ProjectsRowLine = inTitle ? .path : SearchHighlight.snippet(page.plainTextCache, query: query).map { .snippet($0) } ?? .path
                ProjectsRow(page: page, line: line, highlight: query)
                    .jfArrival(index, rise: 6)
                    .tag(SidebarItem.page(page.uuid))
                    .contextMenu { PageMenuItems(page: page, actions: actions) } preview: { PagePeek(page: page) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(ProjectsRowMetrics.insets)
                    .listRowSeparator(.hidden)
            }
        } header: {
            if !found.isEmpty {
                ProjectsSectionLabel(Text("\(found.count) results"))
            }
        }
    }

    // MARK: - Menu

    /// The order of the pages, every page opened or folded at once, and the trash.
    private var menu: some View {
        Menu {
            Button { desk.draft = FolderDraft() } label: { Label("New Folder…", glyph: .folder) }
            if look == .folders {
                Button { withAnimation(Theme.Motion.standard) { desk.chosen = [] } } label: { Label("Choose Several", glyph: .checkCircle) }
            }
            SortPicker(sort: $sort)
            if look == .tree {
                Section {
                    Button { setAllOpen(true) } label: { Label("Expand All", glyph: .indent) }
                    Button { setAllOpen(false) } label: { Label("Collapse All", glyph: .list) }
                }
            }
            Section {
                Button {
                    appModel.show(.trash)
                } label: {
                    Label {
                        Text("Trash")
                        if trashCount > 0 { Text("\(trashCount) pages") }
                    } icon: {
                        Glyph.trash.controlImage
                    }
                }
            }
        } label: {
            Label("More", glyph: .moreHorizontal)
        }
    }

    private func setAllOpen(_ open: Bool) {
        let parents = livePages.filter { $0.kind != .row && !$0.visibleChildren.isEmpty }.map(\.uuid)
        withAnimation(Theme.Motion.standard) {
            if open {
                appModel.expandedPages.formUnion(parents)
            } else {
                appModel.expandedPages.subtract(parents)
            }
        }
    }

    // MARK: - Actions

    private var actions: PageActions { desk.actions(modelContext, appModel) }

    private func createPage(parent: Page?) {
        let page = repository.createPage(parent: parent)
        if let parent { appModel.expandedPages.insert(parent.uuid) }
        appModel.open(page)
    }
}

/// The favorites side by side, each its face and its name.
private struct FavoriteStrip: View {
    let pages: [Page]
    let desk: LibraryDesk
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ShelfTitle("Favorites")
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Theme.Space.m) {
                    ForEach(Array(pages.enumerated()), id: \.element.uuid) { index, page in
                        Button { page.isFolder ? appModel.openFolder(page) : appModel.open(page) } label: {
                            VStack(spacing: 6) {
                                PageGlyph(page: page, size: 54)
                                Text(page.displayTitle).font(.caption.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.center)
                            }
                            .frame(width: 78)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.pressableCard)
                        .contextMenu { PageMenuItems(page: page, actions: desk.actions(modelContext, appModel)) } preview: { PagePeek(page: page) }
                        .jfArrival(index, rise: 8)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}
