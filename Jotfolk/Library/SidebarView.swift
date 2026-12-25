import SwiftUI
import JotfolkCore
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
    @State private var folderDraft: FolderDraft?
    /// A project shared with this account, about to be left.
    @State private var leaving: Page?
    @State private var showsAccount = false
    @State private var showsBell = false
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" && !$0.isChecked }) private var todos: [Block]
    @AppStorage("account.name") private var accountName = ""

    private var repository: PageRepository { PageRepository(context: modelContext) }

    /// On iPhone rows sit on paper cards; the sidebar keeps the system's own look.
    private var rowBackground: Color? { mode == .tab ? Theme.paper : nil }

    /// Section titles as written over a short stroke of Pages' sky, like the Pages tab on iPhone.
    /// The sidebar still folds a section away from its title.
    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        InkSectionLabel(title, paint: .sky)
    }

    /// The pages others shared with this account, shown apart from its own.
    private var sharedRoots: Set<UUID> { AccountSpaces.shared.current?.sync.sharedWithMeRoots ?? [] }

    private var rootPages: [Page] {
        let shared = sharedRoots
        return roots.filter { $0.kind != .row && !shared.contains($0.uuid) }.sorted(by: Page.siblingOrder)
    }

    private var sharedPages: [Page] {
        let shared = sharedRoots
        guard !shared.isEmpty else { return [] }
        return livePages.filter { shared.contains($0.uuid) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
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
                case .folder(let id): appModel.show(.folder(id))
                case .trash: appModel.show(.trash)
                case .home, .calendar, .library, .smart, nil: break
                }
            })
        }
    }

    var body: some View {
        switch mode {
        case .sidebar:
            list
                .listStyle(.sidebar)
                .jfGroupedBackground()
                .safeAreaInset(edge: .top, spacing: 0) {
                    SidebarSearchField(text: $searchText)
                        .padding(.horizontal, Theme.Space.m)
                        .padding(.bottom, Theme.Space.s)
                }
                // The account, at the foot of the sidebar.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    accountButton
                        .background {
                            LinearGradient(stops: [.init(color: Theme.page.opacity(0), location: 0), .init(color: Theme.page, location: 0.24)], startPoint: .top, endPoint: .bottom)
                                .padding(.top, -16)
                                .ignoresSafeArea(edges: .bottom)
                        }
                }
                .sheet(isPresented: $showsAccount) {
                    AccountView().presentationBackground(Theme.page)
                }
                .sheet(isPresented: $showsBell) { NotificationsView().presentationBackground(Theme.page) }
                .onChange(of: appModel.selection) { showsAccount = false; showsBell = false }
                .navigationTitle("Jotfolk")
        case .tab:
            // The iPhone Projects tab has its own screen, in Home's style (`ProjectsView`).
            ProjectsView()
        }
    }

    /// Who's in, and what's new for them, whatever the screen beside shows.
    private var accountButton: some View {
        HStack(spacing: 0) {
            accountRow
            InkBellButton(hasNews: Bell.shared.hasNews(todos: todos)) { showsBell = true }
                .font(.system(size: Theme.Size.title))
                .foregroundStyle(Theme.ink)
                .buttonStyle(.plain)
                .frame(width: Theme.Control.touch, height: Theme.Control.touch)
                .contentShape(.rect)
                .padding(.trailing, Theme.Space.s)
        }
    }

    private var accountRow: some View {
        Button {
            showsAccount = true
        } label: {
            HStack(spacing: Theme.Space.s) {
                AccountAvatar(name: accountName, size: 28, isMe: true)
                Text(accountName.isEmpty ? String(localized: "Account") : accountName)
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.s)
            .padding(.vertical, Theme.Space.xs + 2)
            .contentShape(.rect(cornerRadius: Theme.Radius.control))
        }
        .buttonStyle(.pressableRow)
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, Theme.Space.s)
        .accessibilityLabel(Text("Account"))
    }

    private var list: some View {
        List(selection: selection) {
            if searchText.isEmpty {
                if mode == .sidebar {
                    Section {
                        // The open place shows its icon painted, like the open tab on iPhone.
                        Label {
                            Text("Home")
                        } icon: {
                            SidebarInkIcon(paint: .honey, isOpen: appModel.selection == .home) {
                                GlyphIcon(.home, size: Theme.Icon.m)
                            }
                        }
                        .tag(SidebarItem.home)
                        Label {
                            Text("Projects")
                        } icon: {
                            SidebarInkIcon(paint: .sky, isOpen: appModel.selection == .library) {
                                GlyphIcon(.notebook, size: Theme.Icon.m)
                            }
                        }
                        .tag(SidebarItem.library)
                        Label {
                            Text("Calendar")
                        } icon: {
                            SidebarInkIcon(paint: .sage, isOpen: appModel.selection == .calendar) {
                                GlyphIcon(.calendarCheck, size: Theme.Icon.m)
                            }
                        }
                        .tag(SidebarItem.calendar)
                        // Jot opens beside whatever is selected, so it doesn't take the selection.
                        Button {
                            withAnimation(Theme.Motion.standard) { appModel.toggleJot() }
                        } label: {
                            Label {
                                HStack {
                                    Text(verbatim: Crew.shared.front.name)
                                    Spacer(minLength: Theme.Space.s)
                                    Text(verbatim: "⌘J")
                                        .font(.jfLabel)
                                        .foregroundStyle(Theme.graphite)
                                }
                            } icon: {
                                SidebarInkIcon(paint: .sky, isOpen: appModel.isAssistantPresented) {
                                    JotTabIcon.image(Crew.shared.front.look.shape).resizable().scaledToFit().frame(width: Theme.Icon.m + 3, height: Theme.Icon.m + 3)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(appModel.isAssistantPresented ? Text("Panel Open") : Text(verbatim: ""))
                    }
                }

                if !favorites.isEmpty {
                    Section {
                        ForEach(favorites) { page in
                            PageRowLabel(page: page)
                                .tag(page.isFolder ? SidebarItem.folder(page.uuid) : .page(page.uuid))
                                .contextMenu { PageMenuItems(page: page, actions: actions) }
                                .listRowBackground(rowBackground)
                        }
                    } header: {
                        sectionTitle("Favorites")
                    }
                }

                Section {
                    PageTree(pages: rootPages, actions: actions)
                        .listRowBackground(rowBackground)
                } header: {
                    HStack {
                        sectionTitle("All Pages")
                        Spacer()
                        if mode == .sidebar {
                        Button {
                            createPage(parent: nil)
                        } label: {
                            InkPlusMark(size: Theme.Icon.m, weight: GlyphStroke.weight)
                        }
                        .buttonStyle(.pressable)
                        .help(Text("New Project"))
                        .accessibilityLabel(Text("New Project"))
                        }
                    }
                }

                if !sharedPages.isEmpty {
                    Section {
                        PageTree(pages: sharedPages, actions: actions)
                            .listRowBackground(rowBackground)
                    } header: {
                        sectionTitle("Shared with Me")
                    }
                }

                Section {
                    Label {
                        Text("Trash")
                    } icon: {
                        GlyphIcon(.trash, size: Theme.Icon.m).foregroundStyle(Theme.graphite)
                    }
                    .tag(SidebarItem.trash)
                    .listRowBackground(rowBackground)
                }
            } else {
                Section {
                    if searchResults.isEmpty {
                        Text("No results")
                            .foregroundStyle(Theme.graphite)
                            .listRowBackground(rowBackground)
                    }
                    ForEach(searchResults) { page in
                        PageRowLabel(page: page, showsPath: true)
                            .tag(page.isFolder ? SidebarItem.folder(page.uuid) : .page(page.uuid))
                    }
                    .listRowBackground(rowBackground)
                } header: {
                    sectionTitle("Results")
                }
            }
        }
        .pullToSync()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                InkPlusButton(title: "New Project") {
                    createPage(parent: nil)
                }
            }
        }
        .leaveProjectConfirmation($leaving)
        .alert("Rename Page", isPresented: isRenaming) {
            TextField("Untitled", text: $renameDraft)
            Button("Rename") {
                if let renaming { repository.rename(renaming, to: renameDraft) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .sheet(item: $moving) { page in
            MovePageSheet(pages: [page])
        }
        .sheet(item: $folderDraft) { FolderSheet(draft: $0) }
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
            duplicate: { page in
                let copy = repository.duplicate(page, title: String(localized: "\(page.displayTitle) (copy)"))
                appModel.open(copy)
            },
            trash: trash,
            leave: { leaving = $0 },
            look: { folderDraft = FolderDraft(page: $0) },
            newFolder: { folderDraft = FolderDraft(parent: $0) }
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
        let ids = page.subtreeIDs, isOpen = appModel.visiblePageID.map(ids.contains) ?? false
        let repository = repository
        appModel.leave(pageIDs: ids)
        Sounds.delete()
        Task { @MainActor in
            // The page on screen fades out whole before it's gone.
            if isOpen { try? await Task.sleep(for: .milliseconds(450)) }
            guard !page.isDeleted else { return }
            withAnimation { repository.trash(page) }
        }
    }
}

/// Callbacks for page rows, provided by the sidebar.
struct PageActions {
    var newSubpage: (Page) -> Void
    var rename: (Page) -> Void
    var toggleFavorite: (Page) -> Void
    var move: (Page) -> Void
    var duplicate: (Page) -> Void
    var trash: (Page) -> Void
    /// Leaving a project shared with this account, from its top (with a confirmation).
    var leave: ((Page) -> Void)? = nil
    /// Its icon and its paint.
    var look: ((Page) -> Void)? = nil
    var newFolder: ((Page) -> Void)? = nil
    var export: ((Page) -> Void)? = nil
}

/// The context-menu items for a page.
struct PageMenuItems: View {
    let page: Page
    let actions: PageActions

    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    /// The shared page it's in, if any.
    private var share: ShareInfo? { AccountSpaces.shared.current?.sync.share(of: page) }

    var body: some View {
        let share = share
        let canEdit = share?.role.canEdit ?? true
        // The top of a page someone shared with this account stays where its owner put it.
        let isSharedRoot = share.map { !$0.isMine && $0.rootPage == page.uuid } ?? false
        // What's done most, in a row; the rest under it, in groups.
        ControlGroup {
            if canEdit {
                Button { actions.newSubpage(page) } label: { Label("New Inside", glyph: .plus) }
                Button { actions.rename(page) } label: { Label("Rename", glyph: .pencil) }
            }
            if !isSharedRoot {
                Button { actions.toggleFavorite(page) } label: { Label("Favorite", glyph: page.isFavorite ? .starOff : .star) }
            }
        }
        Section {
            if supportsMultipleWindows {
                Button { openWindow(value: WindowTarget(pageID: page.uuid)) } label: { Label("Open in New Window", glyph: .windowPlus) }
            }
            if canEdit {
                if page.isFolder, let newFolder = actions.newFolder {
                    Button { newFolder(page) } label: { Label("New Folder Inside", glyph: .folder) }
                }
                if let look = actions.look {
                    Button { look(page) } label: { Label("Icon and Color…", glyph: .palette) }
                }
                if page.kind == .document {
                    Button { actions.duplicate(page) } label: { Label("Duplicate", glyph: .duplicate) }
                }
                if !isSharedRoot {
                    Button { actions.move(page) } label: { Label("Move To…", glyph: .cornerDownRight) }
                }
            }
        }
        if canEdit, !isSharedRoot {
            Section {
                Button(role: .destructive) { actions.trash(page) } label: { Label("Move to Trash", glyph: .trash) }
            }
        }
        // Someone else's project can't be trashed from here; it can be left.
        if isSharedRoot, let leave = actions.leave {
            Divider()
            Button(role: .destructive) { leave(page) } label: { Label("Leave Project", glyph: .logOut) }
        }
    }
}

/// A place's icon in the sidebar: gray at rest; when it is open, ink lines on a patch of its
/// paint that blooms in, as the tab bar paints its open tab.
private struct SidebarInkIcon<Icon: View>: View {
    let paint: InkPaint
    let isOpen: Bool
    @ViewBuilder let icon: Icon

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        icon
            .foregroundStyle(isOpen ? Theme.ink : Theme.graphite)
            .background {
                if isOpen {
                    ZStack {
                        InkBlob(variant: 1).fill(paint.fill.opacity(0.92))
                        InkBlob(variant: 1).stroke(paint.rim.opacity(0.55), lineWidth: 0.8)
                    }
                    .frame(width: Theme.Icon.m * 0.8, height: Theme.Icon.m * 0.72)
                    .offset(x: Theme.Icon.m * 0.03, y: Theme.Icon.m * 0.08)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : Theme.Motion.lively, value: isOpen)
    }
}

/// The sidebar's search field, with the Glyphfolk magnifier (the system's search field
/// brings its own icons).
private struct SidebarSearchField: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            GlyphIcon(.searchSoft, size: Theme.Icon.m)
                .foregroundStyle(Theme.graphite)
            TextField("Search", text: $text)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .submitLabel(.search)
                #if os(iOS)
                .autocorrectionDisabled()
                #endif
        }
        .padding(.horizontal, Theme.Space.m)
        .frame(height: 36)
        .jfWell(radius: Theme.Radius.control)
        #if os(macOS)
        .onExitCommand { text = "" }
        #endif
    }
}

