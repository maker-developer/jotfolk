import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// A folder, open: its name over a field of its own paint with the folder standing at its edge,
// what's next in it, its notes, its folders and its pages.

// MARK: - The painted top

/// Hand-cut along its lower edge, higher on the left.
struct Swoop: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let y = rect.maxY, w = rect.width
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: y - 2))
        path.addCurve(to: CGPoint(x: rect.midX, y: y - 9), control1: CGPoint(x: w * 0.85, y: y - 1), control2: CGPoint(x: w * 0.66, y: y - 3))
        path.addCurve(to: CGPoint(x: rect.minX, y: y - 22), control1: CGPoint(x: w * 0.33, y: y - 16), control2: CGPoint(x: w * 0.18, y: y - 23))
        path.closeSubpath()
        return path
    }
}

/// Where the brush left the paint thinner.
struct HeroStrokes: View {
    var body: some View {
        Canvas { context, size in
            for (index, stroke) in ([(0.14, 0.03, 0.5), (0.2, 0.05, 0.27), (0.26, 0.03, 0.16), (0.68, 0.46, 0.8)] as [(CGFloat, CGFloat, CGFloat)]).enumerated() {
                let y = stroke.0 * size.height
                var path = Path()
                path.move(to: CGPoint(x: stroke.1 * size.width, y: y + 2))
                path.addQuadCurve(to: CGPoint(x: stroke.2 * size.width, y: y - 2), control: CGPoint(x: (stroke.1 + stroke.2) / 2 * size.width, y: y - 5))
                context.stroke(path, with: .color(.white.opacity(index.isMultiple(of: 2) ? 0.1 : 0.06)), style: StrokeStyle(lineWidth: index.isMultiple(of: 2) ? 5 : 2.4, lineCap: .round))
            }
        }
    }
}

struct ShelfHero<Picture: View, Chip: View>: View {
    let title: String
    let line: Text
    let paint: Gouache
    var photo: UIImage?
    /// To-dos done and all of them, when there are enough to say so.
    var progress: (done: Int, total: Int)?
    let width: CGFloat
    @ViewBuilder let chip: Chip
    /// The folder, this wide.
    @ViewBuilder let picture: (CGFloat) -> Picture
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .title) private var letters: CGFloat = 1

    static var isWideOver: CGFloat { 640 }
    /// The paint goes on this far over the top, so pulling down never shows the page.
    private static var over: CGFloat { 900 }

    var body: some View {
        let isWide = width > Self.isWideOver, stacks = type.isAccessibilitySize
        let size: CGFloat = isWide ? 236 : stacks ? 130 : min(168, width * 0.42)
        ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 7) {
                chip
                Text(verbatim: title)
                    .font(.system(size: (isWide ? 36 : 29) * letters, weight: .bold))
                    .tracking(-0.5)
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                line.font(.subheadline).foregroundStyle(PageFormat.cream.opacity(0.92)).lineLimit(2)
                if let progress { bar(progress) }
            }
            .foregroundStyle(PageFormat.cream)
            .padding(.leading, isWide ? 32 : Theme.Space.l)
            .padding(.trailing, stacks ? Theme.Space.l : size + (isWide ? 70 : 24))
            .padding(.top, stacks ? size * 0.8 : isWide ? 34 : 14)
            .padding(.bottom, 42)
            .frame(maxWidth: .infinity, minHeight: size * FolderPicture.ratio + (isWide ? 34 : 6), alignment: .bottomLeading)
            picture(size)
                .padding(.trailing, isWide ? 36 : 12)
                .offset(y: 17)
                .frame(maxHeight: stacks ? .infinity : nil, alignment: .top)
        }
        .background(alignment: .bottom) {
            GeometryReader { proxy in
                field(CGSize(width: proxy.size.width, height: proxy.size.height + Self.over), isWide: isWide)
                    .offset(y: -Self.over)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func field(_ size: CGSize, isWide: Bool) -> some View {
        ZStack {
            Swoop().fill(paint.under)
            Swoop().fill(.black.opacity(0.2))
            ZStack {
                paint.under
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill().frame(width: size.width, height: 420).clipped().frame(maxHeight: .infinity, alignment: .bottom)
                    LinearGradient(colors: [.black.opacity(0.28), .black.opacity(0.58)], startPoint: .top, endPoint: .bottom).frame(height: 420).frame(maxHeight: .infinity, alignment: .bottom)
                } else {
                    LinearGradient(colors: [.black.opacity(0.03), .black.opacity(0.18)], startPoint: .top, endPoint: .bottom).frame(height: 300).frame(maxHeight: .infinity, alignment: .bottom)
                    HeroStrokes().frame(height: 260).frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(Swoop())
            .offset(y: -4)
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    private func bar(_ progress: (done: Int, total: Int)) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Capsule().fill(PageFormat.cream.opacity(0.24)).frame(height: 7)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in Capsule().fill(PageFormat.cream).frame(width: max(7, proxy.size.width * CGFloat(progress.done) / CGFloat(max(progress.total, 1)))) }
                }
                .frame(maxWidth: 240)
            Text("\(progress.done) of \(progress.total) done").font(.footnote).foregroundStyle(PageFormat.cream.opacity(0.92))
        }
        .padding(.top, 4)
        .animation(Theme.Motion.gentle, value: progress.done)
        .accessibilityElement(children: .combine)
    }
}

/// The way back up, over the paint.
private struct WayUp: View {
    let title: String
    let action: () -> Void
    @Environment(AppModel.self) private var appModel

    var body: some View {
        Button { if !appModel.handsFull { action() } } label: {
            HStack(spacing: 4) {
                GlyphIcon(.chevronLeft, size: 13, weight: 2.6)
                Text(verbatim: title).lineLimit(1)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(PageFormat.cream)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(.black.opacity(0.2), in: .capsule)
            .contentShape(.rect.inset(by: -8))
        }
        .buttonStyle(.pressable)
    }
}

/// A folder that opens as it arrives.
private struct ArrivingFolder<Content: View>: View {
    @ViewBuilder let content: (CGFloat) -> Content
    @State private var open: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content(open)
            .onAppear {
                guard open == 0 else { return }
                if reduceMotion { open = 0.55 } else { withAnimation(Theme.Motion.lively.delay(0.14)) { open = 0.55 } }
            }
    }
}

extension View {
    /// The bar over the paint: light while it's over it, and with the title once its own has gone.
    fileprivate func heroBar(title: String, isPassed: Bool) -> some View {
        navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(verbatim: title).font(.headline).foregroundStyle(Theme.ink).lineLimit(1).opacity(isPassed ? 1 : 0).accessibilityHidden(!isPassed)
                }
            }
            .toolbarColorScheme(isPassed ? nil : .dark, for: .navigationBar)
            .animation(Theme.Motion.quick, value: isPassed)
    }
}

// MARK: - A folder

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

struct FolderView: View {
    let folder: Page
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }) private var livePages: [Page]
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" }) private var todos: [Block]
    @State private var desk = LibraryDesk()
    @State private var width: CGFloat = 0
    @State private var isPassed = false
    @State private var photo: UIImage?

    var body: some View {
        let index = appModel.library.read(pages: livePages, todos: todos), fact = index[folder]
        let view = LibraryStore.shared.view(folder.uuid), inside = view.sorted(fact.inside, index)
        let folders = inside.filter { index[$0].isFolder }, pages = inside.filter { !index[$0].isFolder }
        let actions = desk.actions(modelContext, appModel), rights = PageRights(folder)
        ShelfScroll(place: folder, desk: desk, index: index, items: folders + pages, isFixed: !rights.canEdit, scrolled: { y in
            let passed = y > 96
            if passed != isPassed { isPassed = passed }
        }) {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                if width > 0 {
                    ShelfHero(title: folder.displayTitle, line: line(fact), paint: folder.gouache, photo: folder.mark.pattern == .photo ? photo : nil,
                              progress: fact.done + fact.open >= 3 ? (fact.done, fact.done + fact.open) : nil, width: width) {
                        if let parent = folder.parent {
                            WayUp(title: parent.displayTitle) { appModel.leaveFolder(to: parent) }
                        } else if !appModel.usesTabs {
                            WayUp(title: String(localized: "Projects")) { appModel.leaveFolder(to: nil) }
                        }
                    } picture: { size in
                        ArrivingFolder { open in
                            Button { if appModel.handsFull { return } else if inside.isEmpty { actions.newSubpage(folder) } else if rights.canEdit { desk.draft = FolderDraft(page: folder) } } label: {
                                FolderStanding(folder: folder, width: size, open: open, showsRibbon: true, isOnItsPaint: true, inside: fact.inside)
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel(inside.isEmpty ? Text("New Page") : Text("Icon and Color…"))
                        }
                    }
                    .padding(.bottom, Theme.Space.s)
                    VStack(alignment: .leading, spacing: Theme.Space.xl) {
                        UpNext(tasks: fact.tasks, today: index.today, limit: width > 600 ? 5 : 3)
                        notes
                        if inside.isEmpty { empty(rights) } else {
                            LibraryShelf(folders: folders, pages: pages, index: index, desk: desk, view: view, width: min(width, 1160) - 2 * margin)
                        }
                    }
                    .padding(.horizontal, margin)
                    .frame(maxWidth: 1160)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, Theme.Space.xxxl)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .background(Theme.page)
        .fadesUnderBar()
        .task(id: folder.mark.pattern == .photo ? folder.coverAssetUUID : nil) { photo = await FolderPhotos.read(folder) }
        .heroBar(title: folder.displayTitle, isPassed: isPassed)
        .toolbar {
            if desk.isChoosing {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { withAnimation(Theme.Motion.standard) { desk.chosen = nil } } }
            } else {
                ToolbarItemGroup(placement: .primaryAction) {
                    if rights.canEdit {
                        Menu {
                            Button { actions.newSubpage(folder) } label: { Label("New Page", glyph: .fileText) }
                            Button { desk.draft = FolderDraft(parent: folder) } label: { Label("New Folder", glyph: .folder) }
                        } label: { Label("Add", glyph: .plus) }
                    }
                    Menu {
                        PageMenuItems(page: folder, actions: actions)
                        Section {
                            Button { withAnimation(Theme.Motion.standard) { desk.chosen = [] } } label: { Label("Choose Several", glyph: .checkCircle) }
                            ShelfViewMenu(place: folder.uuid)
                            Button { appModel.open(folder) } label: { Label("Open as Page", glyph: .fileText) }
                        }
                    } label: { Label("More", glyph: .moreHorizontal) }
                }
            }
        }
        .tint(Theme.ink)
        .choosingBar(desk, items: folders + pages)
        .libraryDesk(desk)
    }

    private var margin: CGFloat { width > ShelfHero<EmptyView, EmptyView>.isWideOver ? 32 : Theme.Space.l }

    private func line(_ fact: PageFact) -> Text {
        fact.inside.isEmpty ? Text("Empty") : Text("\(fact.inside.count) pages · \(fact.last, format: .relative(presentation: .named))")
    }

    /// What's written on the folder's own page.
    @ViewBuilder
    private var notes: some View {
        if let words = folder.homePreview(limit: 220) {
            Button { if !appModel.handsFull { appModel.open(folder) } } label: {
                HStack(alignment: .top, spacing: 14) {
                    PaperIcon(paper: FolderPaper(kind: .doc, tint: PageFormat.document.paint), width: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Folder Notes").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(verbatim: words).font(.jfSecondary).foregroundStyle(Theme.graphite).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.pressableRow)
        }
    }

    private func empty(_ rights: PageRights) -> some View {
        VStack(spacing: Theme.Space.s) {
            Text("This folder is empty").font(.jfBody.weight(.semibold)).foregroundStyle(Theme.ink)
            Text("Add a page, or carry one here from Projects.").font(.jfSecondary).foregroundStyle(Theme.graphite).multilineTextAlignment(.center)
            if rights.canEdit {
                EmptyScreenButton("New Page") { if !appModel.handsFull { desk.actions(modelContext, appModel).newSubpage(folder) } }.padding(.top, Theme.Space.s)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }
}

/// The first things to do in a folder, wherever in it they're written, to tick off or put off.
private struct UpNext: View {
    let tasks: [Block]
    let today: DueDay
    let limit: Int
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    /// Ticked a moment ago: still in sight, crossed out.
    @State private var leaving: [(block: Block, at: Int)] = []

    /// Those just ticked keep their place.
    private var shown: [Block] {
        var list = tasks
        for gone in leaving.sorted(by: { $0.at < $1.at }) where !tasks.contains(where: { $0.uuid == gone.block.uuid }) { list.insert(gone.block, at: min(gone.at, list.count)) }
        return Array(list.prefix(limit))
    }

    @MainActor
    private var actions: HomeActions {
        var actions = HomeActions()
        actions.open = { page, _ in if !appModel.handsFull { appModel.open(page) } }
        actions.toggle = { block in
            guard !appModel.handsFull else { return }
            let wasOpen = DayProgress.isOpenToday(block, today: today)
            if !block.isChecked {
                leaving.append((block, shown.firstIndex { $0.uuid == block.uuid } ?? 0))
                Task {
                    try? await Task.sleep(for: .seconds(1.3))
                    withAnimation(Theme.Motion.standard) { leaving.removeAll { $0.block.uuid == block.uuid } }
                }
            }
            withAnimation(Theme.Motion.quick) { PageRepository(context: modelContext).toggleDone(block, today: today) }
            DayProgress.didToggle(block, wasOpenToday: wasOpen, today: today)
            if block.reminderTime != nil { ReminderScheduler.shared.refreshSoon() }
        }
        actions.postpone = { block in
            let repository = PageRepository(context: modelContext), before = block.dueDay, rule = block.repeatRule
            let put: @MainActor (DueDay?) -> Void = { day in
                repository.setDue(block, day)
                if let rule { repository.setRepeat(block, rule) }
                ReminderScheduler.shared.refreshSoon()
            }
            withAnimation(Theme.Motion.lively) { put(today.adding(days: 1)) }
            appModel.undo.offer("Moved to tomorrow") { put(before) }
        }
        return actions
    }

    var body: some View {
        let shown = shown
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                ShelfTitle("Up Next", count: tasks.count)
                VStack(spacing: 0) {
                    ForEach(shown, id: \.uuid) { block in
                        if let page = block.page {
                            WidgetTaskRow(task: WidgetTask(block: block, page: page, due: block.dueDay ?? today), today: today, actions: actions)
                                .disabled(!PageRights(page).canEdit)
                                .frame(minHeight: 48)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
            }
            .animation(Theme.Motion.standard, value: shown.map(\.uuid))
        }
    }
}

// MARK: - A folder that fills itself

struct SmartFolderView: View {
    let id: UUID
    @Environment(AppModel.self) private var appModel
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }) private var livePages: [Page]
    @Query(filter: #Predicate<Block> { $0.typeRaw == "todo" }) private var todos: [Block]
    @State private var desk = LibraryDesk()
    @State private var width: CGFloat = 0
    @State private var isPassed = false
    @State private var pictures = 0

    var body: some View {
        let _ = pictures
        if let saved = LibraryStore.shared.saved(id) {
            let index = appModel.library.read(pages: livePages, todos: todos), mark = PageMark(saved.icon), paint = Gouache(named: mark.paint) ?? .sky
            let found = appModel.library.pages(saved.query), view = LibraryStore.shared.view(id)
            let all = view.order == .manual ? found : view.sorted(found, index)
            let folders = all.filter { index[$0].isFolder }, pages = all.filter { !index[$0].isFolder }
            ShelfScroll(place: nil, desk: desk, index: index, items: folders + pages, isFixed: true, scrolled: { y in if (y > 96) != isPassed { isPassed = y > 96 } }) {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    if width > 0 {
                        ShelfHero(title: saved.name, line: words(saved, index, found.count), paint: paint, width: width) {
                            if !appModel.usesTabs { WayUp(title: String(localized: "Projects")) { appModel.leaveFolder(to: nil) } }
                        } picture: { size in
                            ArrivingFolder { open in
                                FolderPicture(paint: paint, sign: mark.sign ?? saved.query.filters.first?.glyph.rawValue ?? Glyph.searchSoft.rawValue, pattern: mark.pattern,
                                              papers: FolderPapers.shared.papers(Array(found.prefix(3))), open: open, fillsItself: true, width: size, isOnItsPaint: true)
                                    .task(id: found.prefix(3).map(\.updatedAt)) { if await FolderPapers.shared.readPictures(Array(found.prefix(3))) { pictures += 1 } }
                            }
                        }
                        Group {
                            if all.isEmpty {
                                VStack(spacing: Theme.Space.xs) {
                                    Text("Nothing here for now").font(.jfBody.weight(.semibold)).foregroundStyle(Theme.ink)
                                    Text("What matches will come in by itself.").font(.jfSecondary).foregroundStyle(Theme.graphite)
                                }
                                .frame(maxWidth: .infinity).padding(.top, 40)
                            } else {
                                LibraryShelf(folders: folders, pages: pages, index: index, desk: desk, view: view, width: min(width, 1160) - 2 * margin)
                            }
                        }
                        .padding(.horizontal, margin)
                        .frame(maxWidth: 1160)
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, Theme.Space.xxxl)
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            }
            .background(Theme.page)
            .fadesUnderBar()
            .heroBar(title: saved.name, isPassed: isPassed)
            .toolbar {
                if desk.isChoosing {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { withAnimation(Theme.Motion.standard) { desk.chosen = nil } } }
                } else {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button { withAnimation(Theme.Motion.standard) { desk.chosen = [] } } label: { Label("Choose Several", glyph: .checkCircle) }
                            ShelfViewMenu(place: id)
                            Divider()
                            SavedFolderMenu(saved: saved, desk: desk)
                        } label: { Label("More", glyph: .moreHorizontal) }
                    }
                }
            }
            .tint(Theme.ink)
            .choosingBar(desk, items: folders + pages)
            .libraryDesk(desk)
        } else {
            VStack(spacing: Theme.Space.s) {
                Text("That folder is gone").font(.jfBody.weight(.semibold)).foregroundStyle(Theme.ink)
                Text("Its pages are where they were.").font(.jfSecondary).foregroundStyle(Theme.graphite)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.page)
            .fadesUnderBar()
            .overlay(alignment: .bottom) { UndoPill(offer: appModel.undo) }
        }
    }

    private var margin: CGFloat { width > ShelfHero<EmptyView, EmptyView>.isWideOver ? 32 : Theme.Space.l }

    /// What it looks for.
    private func words(_ saved: SavedFolder, _ index: LibraryIndex, _ count: Int) -> Text {
        var parts = saved.query.trimmed.isEmpty ? [] : ["“\(saved.query.trimmed)”"]
        parts += LibraryFilter.allCases.filter(saved.query.filters.contains).map { String(localized: $0.title) }
        if let place = saved.query.place.flatMap({ index.facts[$0]?.page.displayTitle }) { parts.append(String(localized: "In \(place)")) }
        return Text(verbatim: ([String(localized: "\(count) pages")] + parts).joined(separator: " · "))
    }
}
