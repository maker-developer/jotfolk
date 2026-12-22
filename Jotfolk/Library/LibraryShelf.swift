import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Folders and pages laid out to be looked through and put in order: folders as real folders with
// their papers in them, pages as rows with their faces. Anything can be dragged onto a folder, and
// several can be chosen at once. Projects and every folder are made of this.

/// How Projects shows what's in it.
enum LibraryLook: String { case folders, tree }

/// A page picked up, as the words that travel with the finger.
enum PageDrag {
    private static let prefix = "jotfolk-page:"
    static func text(_ page: Page) -> String { prefix + page.uuid.uuidString }
    static func id(_ text: String) -> UUID? { text.hasPrefix(prefix) ? UUID(uuidString: String(text.dropFirst(prefix.count))) : nil }
}

/// What's asked about a page from its menu, the same wherever it's shown.
@MainActor
@Observable
final class LibraryDesk {
    var renaming: Page?
    var newName = ""
    var moving: [Page] = []
    var leaving: Page?
    var draft: FolderDraft?
    /// The pages chosen, while choosing; `nil` when a tap opens.
    var chosen: Set<UUID>?

    func actions(_ context: ModelContext, _ appModel: AppModel) -> PageActions {
        let repository = PageRepository(context: context)
        return PageActions(
            newSubpage: { parent in
                let page = repository.createPage(parent: parent)
                appModel.expandedPages.insert(parent.uuid)
                appModel.open(page)
            },
            rename: { page in
                self.newName = page.title
                self.renaming = page
            },
            toggleFavorite: { page in withAnimation(Theme.Motion.quick) { repository.setFavorite(page, !page.isFavorite) } },
            move: { self.moving = [$0] },
            duplicate: { page in appModel.open(repository.duplicate(page, title: String(localized: "\(page.displayTitle) (copy)"))) },
            trash: { page in
                // Leave the page if it (or an ancestor of it) is being trashed.
                appModel.leave(pageIDs: page.subtreeIDs)
                Sounds.delete()
                withAnimation { repository.trash(page) }
            },
            leave: { self.leaving = $0 },
            look: { self.draft = FolderDraft(page: $0) },
            newFolder: { self.draft = FolderDraft(parent: $0) }
        )
    }

    func toggle(_ page: Page) {
        if chosen?.contains(page.uuid) == true { chosen?.remove(page.uuid) } else { chosen?.insert(page.uuid) }
    }
}

extension View {
    /// The questions of a desk: a new name, where to move, how it looks.
    func libraryDesk(_ desk: LibraryDesk) -> some View { modifier(LibraryDeskSheets(desk: desk)) }
}

private struct LibraryDeskSheets: ViewModifier {
    @Bindable var desk: LibraryDesk
    @Environment(\.modelContext) private var modelContext

    func body(content: Content) -> some View {
        content
            .leaveProjectConfirmation($desk.leaving)
            .alert("Rename Page", isPresented: Binding(get: { desk.renaming != nil }, set: { if !$0 { desk.renaming = nil } })) {
                TextField("Untitled", text: $desk.newName)
                Button("Rename") {
                    if let page = desk.renaming { PageRepository(context: modelContext).rename(page, to: desk.newName) }
                    desk.renaming = nil
                }
                Button("Cancel", role: .cancel) { desk.renaming = nil }
            }
            .sheet(isPresented: Binding(get: { !desk.moving.isEmpty }, set: { if !$0 { desk.moving = [] } })) {
                MovePageSheet(pages: desk.moving) { withAnimation(Theme.Motion.standard) { desk.chosen = nil } }
            }
            .sheet(item: $desk.draft) { FolderSheet(draft: $0) }
    }
}

// MARK: - The shelf

/// The folders of a place, then its pages.
struct LibraryShelf: View {
    let pages: [Page]
    let desk: LibraryDesk
    var pagesTitle: LocalizedStringKey = "Pages"
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let folders = pages.filter(\.isFolder)
        let loose = pages.filter { !$0.isFolder }
        let actions = desk.actions(modelContext, appModel)
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            if !folders.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    ShelfTitle("Folders", count: folders.count)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 148, maximum: 210), spacing: Theme.Space.m)], spacing: Theme.Space.m) {
                        ForEach(Array(folders.enumerated()), id: \.element.uuid) { index, folder in
                            FolderCard(folder: folder, desk: desk, actions: actions, isTall: folders.contains { $0.displayTitle.count > 14 }).jfArrival(index, rise: 12)
                        }
                    }
                }
            }
            if !loose.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    ShelfTitle(folders.isEmpty ? pagesTitle : "Pages", count: loose.count)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: Theme.Space.xl, alignment: .top)], spacing: 0) {
                        ForEach(Array(loose.enumerated()), id: \.element.uuid) { index, page in
                            ShelfRow(page: page, desk: desk, actions: actions).jfArrival(min(index + folders.count, 14), rise: 8)
                        }
                    }
                }
            }
        }
    }
}

struct ShelfTitle: View {
    let title: LocalizedStringKey
    var count: Int?

    init(_ title: LocalizedStringKey, count: Int? = nil) {
        self.title = title
        self.count = count
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(title).font(.jfHeading3).foregroundStyle(Theme.ink)
            if let count { Text(count, format: .number).font(.subheadline).monospacedDigit().foregroundStyle(Theme.graphite) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A folder on the shelf. What's dropped on it goes in, and it leans open to take it.
struct FolderCard: View {
    let folder: Page
    let desk: LibraryDesk
    let actions: PageActions
    /// Room for two lines of name, when some folder beside it needs them.
    var isTall = false
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @State private var isOver = false
    @State private var taken = 0

    var body: some View {
        let count = folder.visibleChildren.count { $0.kind != .row }
        let isChosen = desk.chosen?.contains(folder.uuid) == true
        Button {
            if desk.chosen != nil { withAnimation(Theme.Motion.quick) { desk.toggle(folder) } } else { appModel.openFolder(folder) }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                folder.folderPicture(width: 112, isOpen: isOver)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 1) {
                    Text(folder.displayTitle).font(.jfBody.weight(.semibold)).foregroundStyle(Theme.ink)
                        .lineLimit(2, reservesSpace: isTall).multilineTextAlignment(.leading).minimumScaleFactor(0.85)
                    Text("\(count) pages").font(.footnote).foregroundStyle(Theme.graphite)
                }
            }
            .padding(Theme.Space.m + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(folder.gouache.paint.opacity(isOver ? 0.2 : 0.085)) }
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(folder.gouache.paint, lineWidth: isOver || isChosen ? 2 : 0) }
            .overlay(alignment: .topTrailing) {
                if desk.chosen != nil {
                    ChoiceMark(isOn: isChosen).padding(12)
                } else if folder.isFavorite {
                    GlyphIcon(.star, size: 16, weight: 2.4).foregroundStyle(Gouache.honey.paint).padding(13)
                }
            }
            .contentShape(.rect(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.pressableCard)
        // Opaque, so nothing shows through it when it's lifted.
        .background(Theme.page, in: .rect(cornerRadius: 22, style: .continuous))
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 22, style: .continuous))
        .contextMenu {
            Button { appModel.open(folder) } label: { Label("Open as Page", glyph: .fileText) }
            PageMenuItems(page: folder, actions: actions)
        }
        .draggable(PageDrag.text(folder))
        .takesPages(into: folder, isOver: $isOver) { taken += 1 }
        .jfFeedback(.jfSuccess, trigger: taken)
        .accessibilityLabel(Text("\(folder.displayTitle), folder"))
        .accessibilityValue(Text("\(count) pages"))
    }
}

/// A page on the shelf: its face, its name, what it is and when it was edited.
struct ShelfRow: View {
    let page: Page
    let desk: LibraryDesk
    let actions: PageActions
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let isChosen = desk.chosen?.contains(page.uuid) == true
        Button {
            if desk.chosen != nil { withAnimation(Theme.Motion.quick) { desk.toggle(page) } } else { appModel.open(page) }
        } label: {
            HStack(spacing: Theme.Space.m) {
                if desk.chosen != nil { ChoiceMark(isOn: isChosen).transition(.move(edge: .leading).combined(with: .opacity)) }
                PageGlyph(page: page, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(page.displayTitle).font(.jfBody.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(page.updatedAt, format: .relative(presentation: .named)).font(.footnote).foregroundStyle(Theme.graphite).lineLimit(1)
                }
                Spacer(minLength: 0)
                if page.isFavorite { GlyphIcon(.star, size: 15, weight: 2.2).foregroundStyle(Gouache.honey.paint) }
            }
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
        .contextMenu { PageMenuItems(page: page, actions: actions) } preview: { PagePeek(page: page) }
        .draggable(PageDrag.text(page)) {
            HStack(spacing: 10) {
                PageGlyph(page: page, size: 30)
                Text(page.displayTitle).font(.jfBody.weight(.medium)).lineLimit(1)
            }
            .padding(12)
            .background(Theme.card, in: .rect(cornerRadius: 14))
        }
    }
}

struct ChoiceMark: View {
    let isOn: Bool

    var body: some View {
        ZStack {
            Circle().fill(isOn ? Theme.accent : Theme.card)
            Circle().strokeBorder(isOn ? .clear : Theme.graphite.opacity(0.5), lineWidth: 1.5)
            if isOn { GlyphIcon(.check, size: 14, weight: 3).foregroundStyle(Theme.onAccent) }
        }
        .frame(width: 23, height: 23)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Pages dropped here move into `folder`, or out of any when there's none.
    func takesPages(into folder: Page?, isOver: Binding<Bool>, taken: @escaping () -> Void = {}) -> some View {
        modifier(TakesPages(folder: folder, isOver: isOver, taken: taken))
    }
}

private struct TakesPages: ViewModifier {
    let folder: Page?
    @Binding var isOver: Bool
    let taken: () -> Void
    @Environment(\.modelContext) private var modelContext

    func body(content: Content) -> some View {
        content.dropDestination(for: String.self) { items, _ in
            let repository = PageRepository(context: modelContext)
            var moved = false
            for item in items {
                guard let id = PageDrag.id(item), let page = repository.page(with: id), page.uuid != folder?.uuid, page.parent?.uuid != folder?.uuid else { continue }
                withAnimation(Theme.Motion.standard) { if (try? repository.move(page, to: folder)) != nil { moved = true } }
            }
            if moved { taken() }
            return moved
        } isTargeted: { over in
            withAnimation(Theme.Motion.quick) { isOver = over }
        }
    }
}

// MARK: - Choosing several

extension View {
    /// The glass bar for what's chosen: move, favorite, trash.
    func choosingBar(_ desk: LibraryDesk) -> some View { modifier(ChoosingBar(desk: desk)) }
}

private struct ChoosingBar: ViewModifier {
    let desk: LibraryDesk
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .toolbar(desk.chosen == nil ? .automatic : .hidden, for: .tabBar)
            #endif
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let chosen = desk.chosen {
                    let repository = PageRepository(context: modelContext)
                    let pages = chosen.compactMap(repository.page(with:))
                    HStack(spacing: Theme.Space.xs) {
                        Text(chosen.isEmpty ? "Choose what to move" : "Chosen: \(chosen.count)")
                            .font(.subheadline.weight(.medium))
                            .contentTransition(.numericText())
                            .padding(.leading, Theme.Space.l)
                        Spacer(minLength: Theme.Space.m)
                        Group {
                            button("Move To…", .folder) { desk.moving = pages }
                            button("Add to Favorites", .star) {
                                withAnimation(Theme.Motion.standard) {
                                    for page in pages { repository.setFavorite(page, true) }
                                    desk.chosen = nil
                                }
                            }
                            button("Move to Trash", .trash) {
                                for page in pages { appModel.leave(pageIDs: page.subtreeIDs) }
                                Sounds.delete()
                                withAnimation(Theme.Motion.standard) {
                                    for page in pages where page.trashedAt == nil { repository.trash(page) }
                                    desk.chosen = nil
                                }
                            }
                        }
                        .disabled(chosen.isEmpty)
                    }
                    .padding(.trailing, Theme.Space.xs)
                    .frame(height: 52)
                    .frame(maxWidth: 460)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(.horizontal, Theme.Space.l)
                    .padding(.bottom, Theme.Space.s)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
    }

    private func button(_ title: LocalizedStringKey, _ glyph: Glyph, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlyphIcon(glyph, size: 21, weight: GlyphStroke.control).foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(title))
    }
}

// MARK: - A folder, open

struct FolderDetail: View {
    let id: UUID
    @Query private var found: [Page]

    init(id: UUID) {
        self.id = id
        _found = Query(filter: #Predicate<Page> { $0.uuid == id })
    }

    var body: some View {
        if let folder = found.first, folder.trashedAt == nil { FolderView(folder: folder) } else { Color.clear.background(Theme.page) }
    }
}

/// What a folder holds: where it is, its own notes if it has any, its folders and its pages.
struct FolderView: View {
    let folder: Page
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @AppStorage("pages.sort") private var sort: ProjectsSort = .manual
    @State private var desk = LibraryDesk()
    @State private var isOut = false

    var body: some View {
        let inside = sort.sorted(folder.visibleChildren.filter { $0.kind != .row })
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                header(inside.count)
                notes
                if inside.isEmpty { empty } else { LibraryShelf(pages: inside, desk: desk) }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(Theme.page)
        .navigationTitle(folder.displayTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if desk.chosen != nil {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { withAnimation(Theme.Motion.standard) { desk.chosen = nil } } }
            } else {
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Button { desk.actions(modelContext, appModel).newSubpage(folder) } label: { Label("New Page", glyph: .fileText) }
                        Button { desk.draft = FolderDraft(parent: folder) } label: { Label("New Folder", glyph: .folder) }
                    } label: {
                        Label("Add", glyph: .plus)
                    }
                    Menu {
                        Button { withAnimation(Theme.Motion.standard) { desk.chosen = [] } } label: { Label("Choose Several", glyph: .checkCircle) }
                        SortPicker(sort: $sort)
                        Divider()
                        Button { appModel.open(folder) } label: { Label("Open as Page", glyph: .fileText) }
                        PageMenuItems(page: folder, actions: desk.actions(modelContext, appModel))
                    } label: {
                        Label("More", glyph: .moreHorizontal)
                    }
                }
            }
        }
        .tint(Theme.ink)
        .choosingBar(desk)
        .libraryDesk(desk)
    }

    private func header(_ count: Int) -> some View {
        HStack(alignment: .center, spacing: Theme.Space.l) {
            folder.folderPicture(width: 124, isOpen: false)
            VStack(alignment: .leading, spacing: 4) {
                path
                Text(folder.displayTitle).font(.title2.weight(.bold)).foregroundStyle(Theme.ink).lineLimit(3)
                Text("\(count) pages").font(.jfSecondary).foregroundStyle(Theme.graphite)
            }
            Spacer(minLength: 0)
        }
    }

    /// The way back out, folder by folder; a page dropped on it leaves this one.
    private var path: some View {
        let parent = folder.parent
        return Button {
            if let parent { parent.isFolder ? appModel.openFolder(parent) : appModel.open(parent) } else { appModel.go(to: .library); if appModel.usesTabs { appModel.goBack() } }
        } label: {
            HStack(spacing: 5) {
                GlyphIcon(.chevronLeft, size: 13, weight: 2.4)
                if let parent { Text(parent.displayTitle).lineLimit(1) } else { Text("Projects") }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(isOut ? Theme.onAccent : Theme.graphite)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(isOut ? Theme.accent : Theme.paper, in: .capsule)
            .contentShape(.rect.inset(by: -8))
        }
        .buttonStyle(.pressable)
        .takesPages(into: parent, isOver: $isOut)
    }

    /// What's written on the folder's own page.
    @ViewBuilder
    private var notes: some View {
        if let words = folder.homePreview(limit: 200) {
            Button { appModel.open(folder) } label: {
                HStack(alignment: .top, spacing: Theme.Space.m) {
                    FormatFace(format: .document, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Folder Notes").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(verbatim: words).font(.jfSecondary).foregroundStyle(Theme.graphite).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .padding(Theme.Space.m + 2)
                .background(Theme.paper, in: .rect(cornerRadius: 18, style: .continuous))
                .contentShape(.rect)
            }
            .buttonStyle(.pressableCard)
        }
    }

    private var empty: some View {
        VStack(spacing: Theme.Space.s) {
            Text("This folder is empty").font(.jfBody.weight(.semibold)).foregroundStyle(Theme.ink)
            Text("Add a page, or drag one onto the folder in Projects.").font(.jfSecondary).foregroundStyle(Theme.graphite).multilineTextAlignment(.center)
            EmptyScreenButton("New Page") { desk.actions(modelContext, appModel).newSubpage(folder) }
                .padding(.top, Theme.Space.s)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }
}

struct SortPicker: View {
    @Binding var sort: ProjectsSort

    var body: some View {
        Picker(selection: $sort.animation(Theme.Motion.standard)) {
            ForEach(ProjectsSort.allCases) { Label($0.title, glyph: $0.glyph).tag($0) }
        } label: {
            Label("Sort By", glyph: .sort)
        }
        .pickerStyle(.menu)
    }
}
