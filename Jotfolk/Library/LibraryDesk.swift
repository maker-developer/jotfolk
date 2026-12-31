import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// How Projects shows what's in it.
enum LibraryLook: String, CaseIterable {
    case folders, tree, map

    var title: LocalizedStringKey {
        switch self {
        case .folders: "Folders"
        case .tree: "Tree"
        case .map: "Map"
        }
    }

    var glyph: Glyph {
        switch self {
        case .folders: .grid
        case .tree: .indent
        case .map: .gitBranch
        }
    }
}

/// What's asked about pages, the same wherever they're shown, and everything done to them, which
/// can always be taken back.
@MainActor
@Observable
final class LibraryDesk {
    var renaming: Page?
    var newName = ""
    var moving: [Page] = []
    var leaving: Page?
    var draft: FolderDraft?
    var exporting: [Page] = []
    /// The pages chosen, while choosing; `nil` when a tap opens.
    var chosen: Set<UUID>? { didSet { if isChoosing != (chosen != nil) { isChoosing = chosen != nil } } }
    /// Whether it's being chosen; what's chosen changes far more often.
    private(set) var isChoosing = false
    @ObservationIgnored let map = ShelfMap()

    // MARK: Done, and undone

    /// Does something to pages and offers to take it back.
    func change(_ words: LocalizedStringResource, _ pages: [Page], _ repository: PageRepository, _ appModel: AppModel, _ body: () -> Void) {
        let before = repository.remember(pages)
        withAnimation(Theme.Motion.standard) { body() }
        appModel.undo.offer(words) { repository.putBack(before) }
    }

    /// Puts pages somewhere, before another or at the end.
    func place(_ words: LocalizedStringResource, _ pages: [Page], in place: Page?, before next: Page? = nil, _ repository: PageRepository, _ appModel: AppModel) {
        let before = repository.remember(pages)
        var keys: [UUID: String] = [:]
        withAnimation(Theme.Motion.standard) { keys = (try? repository.place(pages, in: place, before: next)) ?? [:] }
        appModel.undo.offer(words) {
            repository.putBack(keys: keys)
            repository.putBack(before)
        }
    }

    /// Only those this account may change; the rest are said, not touched.
    private func allowed(_ pages: [Page], toMove: Bool = false) -> [Page] {
        pages.filter { page in
            let rights = PageRights(page)
            return page.trashedAt == nil && (toMove ? rights.canMove : rights.canEdit)
        }
    }

    func move(_ pages: [Page], to place: Page?, _ repository: PageRepository, _ appModel: AppModel) {
        let pages = repository.topmost(allowed(pages, toMove: true)).filter { page in page.parent?.uuid != place?.uuid && !(place.map(page.contains) ?? false) }
        guard !pages.isEmpty, place.map({ PageRights($0).canEdit }) ?? true else {
            if !pages.isEmpty { appModel.undo.offer("This page can't be moved", button: "OK") {} }
            return
        }
        self.place("\(pages.count) pages moved to \(place?.displayTitle ?? String(localized: "Projects"))", pages, in: place, repository, appModel)
        Sounds.play(.drop)
        chosen = chosen == nil ? nil : []
    }

    /// A new folder with these in it, in the place of the first, to be named.
    func gather(_ pages: [Page], beside first: Page, _ repository: PageRepository, _ appModel: AppModel) {
        let pages = repository.topmost(allowed(pages, toMove: true))
        guard !pages.isEmpty, first.parent.map({ PageRights($0).canEdit }) ?? true else { return }
        let before = repository.remember(pages), parent = pages.contains { $0.uuid == first.uuid } ? first.parent : pages[0].parent
        var folder: Page!
        var keys: [UUID: String] = [:]
        withAnimation(Theme.Motion.lively) {
            folder = repository.createPage(title: String(localized: "New Folder"), icon: PageMark(paint: (Gouache.born.randomElement() ?? .sky).rawValue, isFolder: true).icon, parent: parent)
            keys = (try? repository.place([folder], in: parent, before: first.parent?.uuid == parent?.uuid ? first : nil)) ?? [:]
            _ = try? repository.place(pages, in: folder)
        }
        Sounds.play(.create)
        chosen = nil
        let id = folder.uuid
        appModel.undo.offer("Folder made") {
            repository.putBack(keys: keys)
            repository.putBack(before)
            // Something else put in it meanwhile keeps it.
            if let folder = repository.page(with: id), folder.visibleChildren.isEmpty {
                appModel.leave(pageIDs: [id])
                repository.deletePermanently(folder)
            }
        }
        draft = FolderDraft(page: folder, isNew: true)
    }

    func trash(_ pages: [Page], _ repository: PageRepository, _ appModel: AppModel) {
        let going = repository.topmost(allowed(pages, toMove: true))
        guard !going.isEmpty else { return }
        for page in going { appModel.leave(pageIDs: page.subtreeIDs) }
        Sounds.delete()
        change("\(going.count) pages moved to the Trash", going, repository, appModel) { for page in going { repository.trash(page) } }
        chosen = nil
    }

    func favorite(_ pages: [Page], _ isFavorite: Bool, _ repository: PageRepository, _ appModel: AppModel) {
        change(isFavorite ? "Added to Favorites" : "Removed from Favorites", pages, repository, appModel) { for page in pages { repository.setFavorite(page, isFavorite) } }
        chosen = nil
    }

    func paint(_ pages: [Page], _ paint: Gouache, _ repository: PageRepository, _ appModel: AppModel) {
        let pages = allowed(pages).filter { $0.gouache != paint }
        guard !pages.isEmpty else { return }
        change("Color changed", pages, repository, appModel) {
            for page in pages {
                var mark = page.mark
                mark.paint = paint.rawValue
                // How it looks isn't what it says: its date stays.
                page.icon = mark.icon
            }
        }
    }

    func rename(_ page: Page, to name: String, _ repository: PageRepository, _ appModel: AppModel) {
        guard page.title != name else { return }
        change("Renamed", [page], repository, appModel) { repository.rename(page, to: name) }
    }

    func duplicate(_ pages: [Page], _ repository: PageRepository, _ appModel: AppModel) -> [Page] {
        var made: [Page] = []
        withAnimation(Theme.Motion.lively) {
            for page in repository.topmost(allowed(pages)) where page.kind == .document {
                let next = Self.after(page, repository)
                let copy = repository.duplicate(page, title: String(localized: "\(page.displayTitle) (copy)"))
                _ = try? repository.place([copy], in: page.parent, before: next)
                made.append(copy)
            }
        }
        let hasDatabases = pages.contains { $0.kind == .database || Self.holdsDatabase($0) }
        guard !made.isEmpty else {
            if hasDatabases { appModel.undo.offer("Databases aren't copied", button: "OK") {} }
            return []
        }
        let ids = made.map(\.uuid)
        appModel.undo.offer(hasDatabases ? "Duplicated. Databases aren't copied" : "Duplicated") {
            for page in ids.compactMap(repository.page(with:)) {
                appModel.leave(pageIDs: page.subtreeIDs)
                repository.deletePermanently(page)
            }
        }
        chosen = nil
        return made
    }

    private static func after(_ page: Page, _ repository: PageRepository) -> Page? {
        let line = page.parent?.visibleChildren ?? repository.rootPages()
        return line.firstIndex { $0.uuid == page.uuid }.flatMap { line.indices.contains($0 + 1) ? line[$0 + 1] : nil }
    }

    private static func holdsDatabase(_ page: Page) -> Bool {
        page.visibleChildren.contains { $0.kind == .database || ($0.kind == .document && holdsDatabase($0)) }
    }

    // MARK: Asked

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
            toggleFavorite: { self.favorite([$0], !$0.isFavorite, repository, appModel) },
            move: { self.moving = [$0] },
            duplicate: { _ = self.duplicate([$0], repository, appModel) },
            trash: { self.trash([$0], repository, appModel) },
            leave: { self.leaving = $0 },
            look: { self.draft = FolderDraft(page: $0) },
            newFolder: { self.draft = FolderDraft(parent: $0) },
            export: { self.exporting = [$0] }
        )
    }

    func toggle(_ page: Page) {
        if chosen?.contains(page.uuid) == true { chosen?.remove(page.uuid) } else { chosen?.insert(page.uuid) }
    }

    /// Lifts a page off its shelf with its menu beside it; a folder shows what it holds.
    func lift(_ page: Page, from place: CGRect, index: LibraryIndex, context: ModelContext, appModel: AppModel) {
        let fact = index[page], floating = appModel.floating
        let menu = PageMenuPanel(page: page, isFolder: fact.isFolder, desk: self, actions: actions(context, appModel))
        if fact.isFolder {
            // The folder itself, without the words under it.
            let width = min(place.width, place.height / FolderPicture.ratio)
            floating.show(page.uuid, at: CGRect(x: place.minX, y: place.minY, width: width, height: width * FolderPicture.ratio), lifted:
                FolderFan(folder: page, inside: fact.inside, start: width, floating: floating) { inside in
                    floating.close { index[inside].isFolder ? appModel.openFolder(inside) : appModel.open(inside) }
                }, menu: menu, isLive: true)
        } else {
            floating.show(page.uuid, at: place, lifted: PageLift(page: page, start: place.size, floating: floating), menu: menu)
        }
    }
}

extension View {
    /// The questions of a desk: a new name, where to move, how it looks, how it goes out.
    func libraryDesk(_ desk: LibraryDesk) -> some View { modifier(LibraryDeskSheets(desk: desk)) }
}

private struct LibraryDeskSheets: ViewModifier {
    @Bindable var desk: LibraryDesk
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    func body(content: Content) -> some View {
        content
            .leaveProjectConfirmation($desk.leaving)
            .alert("Rename Page", isPresented: Binding(get: { desk.renaming != nil }, set: { if !$0 { desk.renaming = nil } })) {
                TextField("Untitled", text: $desk.newName)
                Button("Rename") {
                    if let page = desk.renaming { desk.rename(page, to: desk.newName, PageRepository(context: modelContext), appModel) }
                    desk.renaming = nil
                }
                Button("Cancel", role: .cancel) { desk.renaming = nil }
            }
            .sheet(isPresented: Binding(get: { !desk.moving.isEmpty }, set: { if !$0 { desk.moving = [] } })) {
                MovePageSheet(pages: desk.moving) { pages, place in
                    desk.move(pages, to: place, PageRepository(context: modelContext), appModel)
                    withAnimation(Theme.Motion.standard) { desk.chosen = nil }
                }
            }
            .sheet(item: $desk.draft) { FolderSheet(draft: $0) }
            .sheet(isPresented: Binding(get: { !desk.exporting.isEmpty }, set: { if !$0 { desk.exporting = [] } })) { ExportSheet(pages: desk.exporting) }
    }
}

// MARK: - Choosing several

extension View {
    /// The glass bar for what's chosen.
    func choosingBar(_ desk: LibraryDesk, items: [Page]) -> some View { modifier(ChoosingBar(desk: desk, items: items)) }
}

private struct ChoosingBar: ViewModifier {
    let desk: LibraryDesk
    /// All there is to choose from here.
    let items: [Page]
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    func body(content: Content) -> some View {
        content
            .toolbar(desk.chosen == nil ? .automatic : .hidden, for: .tabBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let chosen = desk.chosen {
                    let repository = PageRepository(context: modelContext)
                    // In the order they're seen, so a folder made of them keeps it.
                    let pages = items.filter { chosen.contains($0.uuid) }
                    HStack(spacing: 0) {
                        Button {
                            withAnimation(Theme.Motion.quick) { desk.chosen = pages.count == items.count ? [] : Set(items.map(\.uuid)) }
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(pages.isEmpty ? "Choose" : "Chosen: \(pages.count)").font(.subheadline.weight(.semibold)).contentTransition(.numericText()).foregroundStyle(Theme.ink)
                                Text(pages.count == items.count ? "Choose None" : "Choose All").font(.caption).foregroundStyle(Theme.accent)
                            }
                            .lineLimit(1)
                            .contentShape(.rect.inset(by: -8))
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, Theme.Space.l)
                        Spacer(minLength: Theme.Space.s)
                        Group {
                            button("Move To…", .cornerDownRight) { desk.moving = pages }
                            button("New Folder with These", .folder) { if let first = pages.first { desk.gather(pages, beside: first, repository, appModel) } }
                            button("Move to Trash", .trash) { desk.trash(pages, repository, appModel) }
                            Menu {
                                ControlGroup {
                                    Button { desk.favorite(pages, true, repository, appModel) } label: { Label("Favorite", glyph: .star) }
                                    Button { _ = desk.duplicate(pages, repository, appModel) } label: { Label("Duplicate", glyph: .duplicate) }
                                    Button { desk.exporting = pages } label: { Label("Export", glyph: .upload) }
                                }
                                Menu {
                                    ForEach(Gouache.allCases) { paint in
                                        Button { desk.paint(pages, paint, repository, appModel) } label: { Label { Text(paint.title) } icon: { Image(uiImage: paint.dot) } }
                                    }
                                } label: { Label("Color", glyph: .palette) }
                            } label: {
                                GlyphIcon(.moreHorizontal, size: 22, weight: 3.2).foregroundStyle(Theme.ink).frame(width: 46, height: 46).contentShape(.rect)
                            }
                            .accessibilityLabel(Text("More"))
                        }
                        .disabled(pages.isEmpty)
                        .opacity(pages.isEmpty ? 0.35 : 1)
                    }
                    .padding(.trailing, Theme.Space.xs)
                    .frame(minHeight: 58)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(maxWidth: 480)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .padding(.horizontal, Theme.Space.l)
                    .padding(.bottom, Theme.Space.s)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
    }

    private func button(_ title: LocalizedStringKey, _ glyph: Glyph, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlyphIcon(glyph, size: 23, weight: GlyphStroke.control).foregroundStyle(Theme.ink).frame(width: 46, height: 46).contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(title))
    }
}

extension Gouache {
    /// A drop of it, for a menu.
    var dot: UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 22, height: 22)).image { context in
            UIColor(paint).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 2, y: 2, width: 18, height: 18))
        }.withRenderingMode(.alwaysOriginal)
    }
}

struct ChoiceMark: View {
    let isOn: Bool

    var body: some View {
        ZStack {
            Circle().fill(isOn ? Theme.accent : Theme.card)
            Circle().strokeBorder(isOn ? .clear : Theme.graphite.opacity(0.5), lineWidth: 1.5)
            if isOn { GlyphIcon(.check, size: 15, weight: 3).foregroundStyle(Theme.onAccent) }
        }
        .frame(width: 25, height: 25)
        .background(Theme.page, in: .circle.inset(by: -2))
        .accessibilityHidden(true)
    }
}
