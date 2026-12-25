import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Projects: every folder and page, on iPhone's tab and on iPad's sidebar place.
///
/// Three ways to see them, from the button in the bar: as folders, with the papers they hold
/// standing in them, the favorites on top and the loose pages after (`LibraryShelf`); as a tree,
/// all at once, whose subpages hang from fine ink guides; or as a map, with what each has to do
/// with the others (`LibraryMap`). The search looks for words and for what
/// pages are (with tasks, databases, from this week…), and what it finds can be kept as a folder
/// that fills itself. On the shelf it's all done by hand: see `ShelfScroll`.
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

    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" })
    private var todos: [Block]

    @State private var searchText = ""
    @State private var filters: Set<LibraryFilter> = []
    @State private var isSearching = false
    /// What the last search found, best first.
    @State private var found: [UUID] = []
    @State private var hasLooked = false
    @State private var width: CGFloat = 0
    @State private var desk = LibraryDesk()
    @AppStorage("pages.look") private var look: LibraryLook = .folders

    private var sort: ProjectsSort { LibraryStore.shared.view(nil).order }
    private var repository: PageRepository { PageRepository(context: modelContext) }

    /// The pages others shared with this account, among its own.
    private var sharedRoots: Set<UUID> { AccountSpaces.shared.current?.sync.sharedWithMeRoots ?? [] }

    /// Everything at the top. In the order they were dragged, what others shared comes after: its
    /// place among the owner's pages is the owner's.
    private func ordered(_ sort: ([Page]) -> [Page]) -> [Page] {
        let shared = sharedRoots, mine = roots.filter { $0.kind != .row && !shared.contains($0.uuid) }
        guard !shared.isEmpty else { return sort(mine) }
        let theirs = livePages.filter { shared.contains($0.uuid) }
        return self.sort == .manual ? sort(mine) + ProjectsSort.title.sorted(theirs) : sort(mine + theirs)
    }

    private var rootPages: [Page] { ordered { sort.sorted($0) } }

    private var favoritePages: [Page] {
        favorites.filter { $0.kind != .row }
    }

    /// What the trash holds: pages thrown away, not the subpages that went with them.
    private var trashCount: Int {
        trashedPages.count { $0.kind != .row && $0.parent?.trashedAt == nil }
    }

    private var query: String {
        searchText.trimmingCharacters(in: .whitespaces)
    }

    private var asked: LibraryQuery { LibraryQuery(words: query, filters: filters) }
    private var looksForSomething: Bool { !asked.isEmpty || isSearching }

    /// Rows push what they stand for; the tab never keeps a selection.
    private var selection: Binding<SidebarItem?> {
        Binding(get: { nil }, set: { item in
            switch item {
            // From a row, not out of a card.
            case .page(let id): appModel.zoomSources[id] = nil; appModel.show(.page(id))
            case .folder(let id): appModel.zoomSources[id] = nil; appModel.show(.folder(id))
            case .smart(let id): appModel.show(.smart(id))
            case .trash: appModel.show(.trash)
            case .calendar, .library, nil: break
            }
        })
    }

    var body: some View {
        let index = appModel.library.read(pages: livePages, todos: todos)
        Group {
            if !looksForSomething, look == .folders {
                shelves(index)
            } else if !looksForSomething, look == .map {
                LibraryMap(roots: rootPages, index: index, desk: desk)
            } else {
                List(selection: selection) {
                    if looksForSomething {
                        search(index)
                    } else {
                        library
                    }
                }
                // Pages as quiet rows straight on the white page, like Today and Jot's conversations.
                .listStyle(.plain)
                // Rows set their own heights, so the subtitle line can sit close under the title.
                .environment(\.defaultMinListRowHeight, 0)
                .listSectionSpacing(Theme.Space.s)
                .scrollDismissesKeyboard(.immediately)
                .overlay(alignment: .bottom) { UndoPill(offer: appModel.undo) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.page)
        .fadesUnderBar()
        .pullToSync()
        // Laid over the list, so the picture sits where the other tabs' do.
        .overlay {
            if !looksForSomething && rootPages.isEmpty {
                ProjectsEmptyState { createPage(parent: nil) }
            }
        }
        .navigationTitle("Projects")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        // Titles and text of every page, always at hand under the title.
        .searchable(text: $searchText, isPresented: $isSearching, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search pages"))
        .onSubmit(of: .search) { LibraryStore.shared.kept.remember(query) }
        .onChange(of: appModel.wordsToFind, initial: true) {
            guard let words = appModel.wordsToFind, appModel.usesTabs else { return }
            appModel.wordsToFind = nil
            searchText = words
            isSearching = true
        }
        .onChange(of: isSearching) { if !isSearching { withAnimation(Theme.Motion.standard) { filters = [] } } }
        // Off the main thread, once the typing rests, keeping what was found until there's more.
        .task(id: asked) {
            guard !asked.isEmpty else { found = []; hasLooked = false; return }
            try? await Task.sleep(for: .milliseconds(query.isEmpty ? 0 : 130))
            guard !Task.isCancelled else { return }
            let facts = appModel.library.read(pages: livePages, todos: todos).searchable(rows: livePages.filter { $0.kind == .row }), asked = asked
            let new = await Task.detached(priority: .userInitiated) { asked.matches(facts) }.value
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.quick) { found = new; hasLooked = true }
        }
        .animation(Theme.Motion.standard, value: looksForSomething)
        .animation(Theme.Motion.standard, value: look)
        .toolbar {
            // Large and at the left, as the calendar's month, on the bar's own line.
            ToolbarItem(placement: .topBarLeading) {
                Text("Projects").font(.title.weight(.bold)).foregroundStyle(Theme.ink).fixedSize().accessibilityAddTraits(.isHeader)
                    // On iPad the bar begins nearer the edge than what's under it.
                    .padding(.leading, appModel.usesTabs ? 0 : width > 640 ? 22 : 6)
            }
            .sharedBackgroundVisibility(.hidden)
            if desk.isChoosing {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { withAnimation(Theme.Motion.standard) { desk.chosen = nil } } }
            } else {
                // No + for pages here: the one in the tab bar opens Create.
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Picker("Show As", selection: $look) {
                            ForEach(LibraryLook.allCases, id: \.self) { look in Label(look.title, glyph: look.glyph).tag(look) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } label: {
                        Label("Show As", glyph: look.glyph)
                    }
                    menu
                }
            }
        }
        .tint(Theme.ink)
        .choosingBar(desk, items: shelfItems(index))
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
                case "peek", "peekpage":
                    let page = arguments[index + 1] == "peek" ? first : rootPages.first { !$0.isFolder && $0.homeSnippet != nil } ?? first
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        desk.lift(page, from: CGRect(x: 30, y: 260, width: 170, height: 143), index: appModel.library.read(pages: livePages, todos: todos), context: modelContext, appModel: appModel)
                    }
                case "menu":
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        appModel.floating.show(UUID(), at: CGRect(x: 200, y: 200, width: 1, height: 1), lifted: Color.clear.frame(width: 1, height: 1), menu: ShelfMenuPanel(place: nil, desk: desk))
                    }
                case "map": look = .map
                case "formats":
                    PreviewDemo.fill(modelContext)
                    LibraryStore.shared.change(nil) { $0.showsSheets = true }
                case "sheets": LibraryStore.shared.change(nil) { $0.showsSheets = true }
                case "small": LibraryStore.shared.change(nil) { $0.size = .small }
                case "large": LibraryStore.shared.change(nil) { $0.size = .large }
                case "filter": isSearching = true; filters = [.checklists, .databases]
                case "smart":
                    let saved = SavedFolder(name: "Lo que falta", icon: "folder/list-todo#coralStripes", query: LibraryQuery(filters: [.tasks]))
                    LibraryStore.shared.kept.saved = [saved]
                    if arguments.contains("-openSmart") { Task { appModel.show(.smart(saved.id)) } }
                case "export": desk.exporting = [first]
                case "patterns":
                    for (page, print) in zip(rootPages.filter(\.isFolder), FolderPattern.allCases) { var mark = page.mark; mark.pattern = print; page.icon = mark.icon }
                default: break
                }
            }
        }
        #endif
    }

    // MARK: - Folders

    /// What's on the shelf, in the order it's seen.
    private func shelfItems(_ index: LibraryIndex) -> [Page] {
        let view = LibraryStore.shared.view(nil)
        let pages = ordered { view.sorted($0, index) }
        return pages.filter { index[$0].isFolder } + pages.filter { !index[$0].isFolder }
    }

    private func shelves(_ index: LibraryIndex) -> some View {
        let view = LibraryStore.shared.view(nil), pages = ordered { view.sorted($0, index) }
        let margin: CGFloat = width > 640 ? 32 : Theme.Space.l, room = min(width, 1160) - 2 * margin
        return ShelfScroll(place: nil, desk: desk, index: index, items: shelfItems(index)) {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                if width > 0 {
                    if !favoritePages.isEmpty { FavoriteStrip(pages: favoritePages, index: index, desk: desk, margin: margin) }
                    LibraryShelf(folders: pages.filter { index[$0].isFolder }, pages: pages.filter { !index[$0].isFolder }, index: index, desk: desk, view: view, width: room, saved: LibraryStore.shared.kept.saved)
                }
            }
            .padding(.horizontal, margin)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: 1160)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .agentPlace(.projects)
        }
    }

    // MARK: - Tree

    @ViewBuilder
    private var library: some View {
        let rootPages = rootPages
        let favoritePages = favoritePages

        if !favoritePages.isEmpty {
            Section {
                // Rows like the rest, as the drawer shows its pinned conversations.
                ForEach(Array(favoritePages.enumerated()), id: \.element.id) { index, page in
                    ProjectsRow(page: page, line: .none)
                        .jfArrival(index)
                        .tag(page.isFolder ? SidebarItem.folder(page.uuid) : .page(page.uuid))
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
                ProjectsTree(pages: rootPages, actions: actions, sort: sort, showsOwner: true, arrival: favoritePages.count)
            } header: {
                ProjectsSectionLabel("All Pages")
            }
            .listSectionSeparator(.hidden)
        }
    }

    // MARK: - Search

    /// What pages can be, to look for, then the last searches or what was found.
    @ViewBuilder
    private func search(_ index: LibraryIndex) -> some View {
        Section {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    // Those asked for come first, then the one the words seem to mean.
                    ForEach(LibraryFilter.allCases.sorted { rank($0) < rank($1) }, id: \.self) { filter in chip(filter) }
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if asked.isEmpty {
                let recent = LibraryStore.shared.kept.recent
                if !recent.isEmpty {
                    ProjectsSectionLabel("Recent Searches").quietRow()
                    ForEach(recent, id: \.self) { words in
                        Button { searchText = words } label: {
                            HStack(spacing: Theme.Space.m) {
                                GlyphIcon(.history, size: 21, weight: GlyphStroke.control).foregroundStyle(Theme.graphite).frame(width: 30)
                                Text(verbatim: words).font(.jfBody).foregroundStyle(Theme.ink).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .quietRow()
                    }
                }
            }
        }
        if !asked.isEmpty {
            let pages = found.compactMap { index.facts[$0]?.page }
            let folders = pages.filter { index[$0].isFolder }, loose = pages.filter { !index[$0].isFolder }
            let rows = found.compactMap { id in index.facts[id] == nil ? livePages.first { $0.uuid == id } : nil }
            if pages.isEmpty, rows.isEmpty {
                if hasLooked {
                // The same picture and words as the drawer's search.
                VStack(spacing: Theme.Space.xs) {
                    NoResultsInk(width: 180).padding(.bottom, Theme.Space.s)
                    Text("No results").font(.jfBody.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("Try other words.").font(.jfSecondary).foregroundStyle(Theme.graphite)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Theme.Space.xxl)
                .quietRow()
                }
            } else {
                HStack {
                    ProjectsSectionLabel(Text("\(pages.count + rows.count) results"))
                    Spacer()
                    if !pages.isEmpty {
                        Button { keep(index) } label: {
                            HStack(spacing: 6) {
                                GlyphIcon(.folder, size: 17, weight: 2)
                                Text("Keep as Folder").font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 13)
                            .frame(height: 34)
                            .background(Theme.accentWash, in: .capsule)
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .quietRow()
            }
            group("Folders", folders)
            group("Pages", loose)
            group("Inside Databases", Array(rows.prefix(20)))
        }
    }

    private func rank(_ filter: LibraryFilter) -> Int {
        let place = LibraryFilter.allCases.firstIndex(of: filter) ?? 0
        if filters.contains(filter) { return place - 200 }
        return query.count > 2 && String(localized: filter.title).localizedStandardContains(query) ? place - 100 : place
    }

    private func chip(_ filter: LibraryFilter) -> some View {
        let isOn = filters.contains(filter)
        return Button { withAnimation(Theme.Motion.quick) { if isOn { filters.remove(filter) } else { filters.insert(filter) } } } label: {
            HStack(spacing: 7) {
                GlyphIcon(filter.glyph, size: 18, weight: 1.9)
                Text(filter.title).font(.subheadline.weight(.medium))
                if isOn { GlyphIcon(.close, size: 12, weight: 3) }
            }
            .foregroundStyle(isOn ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 38)
            .background(isOn ? Theme.accent : Theme.well.opacity(0.7), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .jfFeedback(.jfSelect, trigger: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder
    private func group(_ title: LocalizedStringKey, _ pages: [Page]) -> some View {
        if !pages.isEmpty {
            let query = query
            Section {
                ForEach(Array(pages.prefix(60).enumerated()), id: \.element.id) { index, page in
                    // Found in the title: where it lives. Found only in the text: the words around it.
                    let inTitle = query.isEmpty || page.displayTitle.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                    let line: ProjectsRowLine = inTitle ? .path : SearchHighlight.snippet(page.plainTextCache, query: query).map { .snippet($0) } ?? .path
                    ProjectsRow(page: page, line: line, highlight: query)
                        .jfArrival(index, rise: 6)
                        .tag(page.isFolder ? SidebarItem.folder(page.uuid) : .page(page.uuid))
                        .contextMenu { PageMenuItems(page: page, actions: actions) } preview: { PagePeek(page: page) }
                        .quietRow()
                }
            } header: { ProjectsSectionLabel(title) }
            .listSectionSeparator(.hidden)
        }
    }

    /// Keeps this search as a folder that fills itself, to be named and dressed.
    private func keep(_ index: LibraryIndex) {
        let name = query.isEmpty ? LibraryFilter.allCases.filter(filters.contains).map { String(localized: $0.title) }.joined(separator: ", ") : query.prefix(1).uppercased() + query.dropFirst()
        let saved = SavedFolder(name: name, icon: PageMark(sign: filters.first?.glyph.rawValue ?? Glyph.searchSoft.rawValue, paint: (Gouache.born.randomElement() ?? .sky).rawValue, isFolder: true).icon, query: asked)
        LibraryStore.shared.kept.remember(query)
        desk.draft = FolderDraft(saved: saved, isNew: true)
    }

    // MARK: - Menu

    /// The order of the pages, every page opened or folded at once, and the trash.
    private var menu: some View {
        Menu {
            Button { desk.draft = FolderDraft() } label: { Label("New Folder…", glyph: .folder) }
            if look == .folders {
                Button { withAnimation(Theme.Motion.standard) { desk.chosen = [] } } label: { Label("Choose Several", glyph: .checkCircle) }
            }
            if look != .map { Section { ShelfViewMenu(place: nil) } }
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

extension View {
    /// A row straight on the page, with the margins of the rest.
    fileprivate func quietRow() -> some View {
        listRowBackground(Color.clear).listRowInsets(ProjectsRowMetrics.insets).listRowSeparator(.hidden)
    }
}

/// The favorites side by side, each its face and its name.
private struct FavoriteStrip: View {
    let pages: [Page]
    let index: LibraryIndex
    let desk: LibraryDesk
    let margin: CGFloat
    /// As wide as its letters need.
    @ScaledMetric(relativeTo: .caption) private var wide: CGFloat = 80
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ShelfTitle("Favorites")
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Theme.Space.m) {
                    ForEach(Array(pages.enumerated()), id: \.element.uuid) { place, page in
                        Button {
                            guard !appModel.handsFull else { return }
                            index[page].isFolder ? appModel.openFolder(page, from: "fav-\(page.uuid)") : appModel.open(page, from: "fav-\(page.uuid)")
                        } label: {
                            VStack(spacing: 6) {
                                // A folder is drawn lower than it's wide: a little larger, it's as tall as the rest.
                                PageGlyph(page: page, size: index[page].isFolder ? 64 : 58)
                                    .frame(width: 64, height: 58, alignment: .bottom)
                                    .pageZoomSource("fav-\(page.uuid)", radius: Theme.Radius.card)
                                Text(page.displayTitle).font(.caption.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.center)
                            }
                            .frame(width: wide)
                            .onShelf(page, in: desk, key: "fav-", takes: false)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.pressableCard)
                        .modifier(PageAccessibility(page: page, actions: desk.actions(modelContext, appModel)))
                        .jfArrival(place, rise: 8)
                    }
                }
                .padding(.horizontal, margin)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -margin)
        }
        .disabled(desk.isChoosing)
        .opacity(!desk.isChoosing ? 1 : 0.35)
    }
}
