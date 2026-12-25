import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// Folders and pages laid out to be looked through and put in order: folders as real folders with
// their papers in them, pages as rows with their faces or as sheets. Projects, every folder and
// the folders that fill themselves are made of this.

// MARK: - The shelf

/// The folders of a place, then its pages.
struct LibraryShelf: View {
    /// Already in the order they're seen.
    let folders: [Page]
    let pages: [Page]
    let index: LibraryIndex
    let desk: LibraryDesk
    let view: LibraryView
    let width: CGFloat
    var pagesTitle: LocalizedStringKey = "Pages"
    /// After the folders, what fills itself.
    var saved: [SavedFolder] = []
    @Environment(\.dynamicTypeSize) private var type

    private var isWide: Bool { width > 600 }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            if !folders.isEmpty || !saved.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ShelfTitle("Folders", count: folders.count + saved.count)
                    let gap: CGFloat = isWide ? 22 : 16
                    let least: CGFloat = switch view.size {
                    case .small: isWide ? 130 : 102
                    case .normal: isWide ? 184 : 150
                    case .large: isWide ? 260 : 300
                    }
                    let columns = type.isAccessibilitySize ? 1 : ShelfGrid.columns(width: width, least: least, gap: gap)
                    let item = type.isAccessibilitySize ? 150 : ShelfGrid.item(width: width, columns: columns, gap: gap)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .top), count: columns), alignment: .leading, spacing: isWide ? 28 : 22) {
                        ForEach(Array(folders.enumerated()), id: \.element.uuid) { place, folder in
                            FolderCard(folder: folder, fact: index[folder], today: index.today, desk: desk, width: item, isSmall: view.size == .small, isSideways: type.isAccessibilitySize)
                                .showsItCanBeHeld(on: .projects, isFirst: place == 0 && !desk.isChoosing, hasShadow: false)
                                .jfArrival(place, rise: 12, blur: false)
                        }
                        ForEach(saved) { SavedFolderCard(saved: $0, index: index, desk: desk, width: item, isSmall: view.size == .small, isSideways: type.isAccessibilitySize) }
                    }
                }
            }
            if !pages.isEmpty {
                VStack(alignment: .leading, spacing: view.showsSheets ? Theme.Space.m : Theme.Space.xs) {
                    ShelfTitle(folders.isEmpty ? pagesTitle : "Pages", count: pages.count)
                    if view.showsSheets {
                        let gap: CGFloat = isWide ? 22 : 16
                        let columns = ShelfGrid.columns(width: width, least: isWide ? 170 : 150, gap: gap), item = ShelfGrid.item(width: width, columns: columns, gap: gap)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .top), count: columns), spacing: 22) {
                            ForEach(pages, id: \.uuid) { PageSheetCard(page: $0, desk: desk, width: item) }
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 36, alignment: .top)], spacing: 0) {
                            ForEach(Array(pages.enumerated()), id: \.element.uuid) { place, page in
                                ShelfRow(page: page, desk: desk).jfArrival(min(place + folders.count, 14), rise: 8)
                            }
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

// MARK: - A folder

extension EnvironmentValues {
    /// How far a folder is open because it's being pressed.
    @Entry fileprivate var pressedOpen: CGFloat = 0
}

/// A folder pressed opens a little under the finger.
private struct FolderPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.pressedOpen, configuration.isPressed ? 0.35 : 0)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(Theme.Motion.lively, value: configuration.isPressed)
    }
}

/// A folder on the shelf, and the one thing worth knowing about what's in it.
struct FolderCard: View {
    let folder: Page
    let fact: PageFact
    let today: DueDay
    let desk: LibraryDesk
    let width: CGFloat
    var isSmall = false
    /// Its words beside it, for large letters.
    var isSideways = false
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let layout = isSideways ? AnyLayout(HStackLayout(alignment: .center, spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
        let isChosen = desk.chosen?.contains(folder.uuid)
        Button {
            guard !appModel.handsFull else { return }
            if desk.chosen != nil { withAnimation(Theme.Motion.quick) { desk.toggle(folder) } } else { appModel.openFolder(folder, from: "shelf-\(folder.uuid)") }
        } label: {
            layout {
                FolderStands(folder: folder, inside: fact.inside, width: width)
                    .pageZoomSource("shelf-\(folder.uuid)", radius: Theme.Radius.panel)
                    .overlay(alignment: .topTrailing) {
                        if let isChosen { ChoiceMark(isOn: isChosen).offset(x: 3, y: width * 0.06).transition(.scale.combined(with: .opacity)) }
                    }
                    .onShelf(folder, in: desk)
                VStack(alignment: .leading, spacing: 1) {
                    Text(folder.displayTitle)
                        .font(isSmall ? .footnote.weight(.semibold) : .callout.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if !isSmall { FolderWords(fact: fact, today: today) }
                }
                .padding(.leading, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
            .opacity(isChosen == false ? 0.72 : 1)
            .offset(y: isChosen == true ? -4 : 0)
        }
        .buttonStyle(FolderPress())
        // Held by its words too; what's dropped goes on the folder itself.
        .onShelf(folder, in: desk, key: "card-", takes: false)
        .agentPlace(.folder(folder.uuid))
        .modifier(Lifted(page: folder))
        .accessibilityLabel(Text("\(folder.displayTitle), folder"))
        .accessibilityValue(fact.spoken(today: today))
        .accessibilityAddTraits(isChosen == true ? .isSelected : [])
        .modifier(PageAccessibility(page: folder, actions: desk.actions(modelContext, appModel)))
    }
}

/// The folder itself, which leans open when it's pressed, pointed at or about to take something.
private struct FolderStands: View {
    let folder: Page
    let inside: [Page]
    let width: CGFloat
    @Environment(AppModel.self) private var appModel
    @Environment(\.pressedOpen) private var pressed
    @State private var isPointed = false

    var body: some View {
        let drop = appModel.carry.drop
        let takes = drop == .into(folder.uuid)
        FolderStanding(folder: folder, width: width, open: takes ? 1 : max(pressed, isPointed ? 0.35 : 0), showsRibbon: true, inside: inside)
            .animation(Theme.Motion.lively, value: takes)
            .animation(Theme.Motion.lively, value: isPointed)
            .overlay {
                // Where it would go, beside this one.
                if drop == .before(folder.uuid) || drop == .after(folder.uuid) {
                    Capsule().fill(Theme.accent).frame(width: 4).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: drop == .before(folder.uuid) ? .leading : .trailing)
                        .offset(x: drop == .before(folder.uuid) ? -11 : 11)
                        .transition(.opacity)
                }
            }
            .onHover { isPointed = $0 }
            .jfFeedback(.jfDone, trigger: takes) { $1 }
    }
}

/// The line under a folder's name.
struct FolderWords: View {
    let fact: PageFact
    let today: DueDay
    @Environment(AppModel.self) private var appModel

    var body: some View {
        Group {
            if appModel.carry.drop == .into(fact.page.uuid) {
                Text("Drop here").foregroundStyle(Theme.accent)
            } else {
                HStack(spacing: 6) {
                if fact.late > 0 { Circle().fill(Theme.overdue).frame(width: 6, height: 6) }
                switch fact.line(today: today, saysLate: false) {
                case .late: EmptyView()
                case .next(let title, let day):
                    let date = Text(DueFormat.label(for: day, today: today))
                    ViewThatFits(in: .horizontal) {
                        Text("\(Text(verbatim: title)), \(date)")
                        Text("Next: \(date)")
                        date
                    }
                case .open(let count):
                    Text("\(count) to do")
                case .pages(let count, let last):
                    if count > 0, let last {
                        ViewThatFits(in: .horizontal) {
                            Text("\(count) pages · \(last, format: .relative(presentation: .named))")
                            Text("\(count) pages")
                        }
                    } else {
                        Text("\(count) pages")
                    }
                }
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(Theme.graphite)
        .lineLimit(1)
    }
}

/// While a page is lifted or carried, its place on the shelf stays, faint.
private struct Lifted: ViewModifier {
    let page: Page
    @Environment(AppModel.self) private var appModel

    func body(content: Content) -> some View {
        let isLifted = appModel.floating.shown?.id == page.uuid
        content
            .opacity(isLifted ? 0 : appModel.carry.holds(page) ? 0.3 : 1)
            .animation(appModel.carry.isOn ? Theme.Motion.quick : nil, value: appModel.carry.isOn)
    }
}

/// All a page's menu offers, for whoever can't hold it.
struct PageAccessibility: ViewModifier {
    let page: Page
    let actions: PageActions

    func body(content: Content) -> some View {
        let rights = PageRights(page)
        content.accessibilityActions {
            if rights.canEdit {
                Button("New Inside") { actions.newSubpage(page) }
                Button("Rename…") { actions.rename(page) }
                Button("Icon and Color…") { actions.look?(page) }
            }
            if rights.canMove {
                Button(page.isFavorite ? "Remove from Favorites" : "Add to Favorites") { actions.toggleFavorite(page) }
                Button("Move To…") { actions.move(page) }
                Button("Move to Trash") { actions.trash(page) }
            }
            if rights.canEdit, page.kind == .document { Button("Duplicate") { actions.duplicate(page) } }
            Button("Export…") { actions.export?(page) }
            if !rights.canMove, rights.canEdit || PageRights.isSharedRoot(page), let leave = actions.leave { Button("Leave Project") { leave(page) } }
        }
    }
}

/// A folder that fills itself, among the others.
struct SavedFolderCard: View {
    let saved: SavedFolder
    let index: LibraryIndex
    let desk: LibraryDesk
    let width: CGFloat
    var isSmall = false
    var isSideways = false
    @State private var pictures = 0
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let pages = appModel.library.pages(saved.query), mark = PageMark(saved.icon)
        let _ = pictures
        let layout = isSideways ? AnyLayout(HStackLayout(alignment: .center, spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
        Button {
            guard !appModel.handsFull else { return }
            appModel.zoomSources[saved.id] = "smart-\(saved.id)"
            appModel.show(.smart(saved.id))
        } label: {
            layout {
                FolderPicture(paint: Gouache(named: mark.paint) ?? .sky, sign: mark.sign ?? saved.query.filters.first?.glyph.rawValue ?? Glyph.searchSoft.rawValue, pattern: mark.pattern,
                              papers: FolderPapers.shared.papers(Array(pages.prefix(3))), fillsItself: true, width: width)
                    .pageZoomSource("smart-\(saved.id)", radius: Theme.Radius.panel)
                    .task(id: pages.prefix(3).map(\.updatedAt)) { if await FolderPapers.shared.readPictures(Array(pages.prefix(3))) { pictures += 1 } }
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: saved.name).font(isSmall ? .footnote.weight(.semibold) : .callout.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                    if !isSmall { Text("\(pages.count) pages").font(.footnote).foregroundStyle(Theme.graphite) }
                }
                .padding(.leading, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(FolderPress())
        .opacity(desk.isChoosing ? 0.35 : 1)
        .disabled(desk.isChoosing)
        .modifier(BusyOnShelf(id: saved.id, desk: desk))
        .contentShape(.contextMenuPreview, .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
        .contextMenu { SavedFolderMenu(saved: saved, desk: desk) }
        .accessibilityLabel(Text("\(saved.name), folder"))
        .accessibilityValue(Text("\(pages.count) pages"))
        .accessibilityHint(Text("Fills itself"))
    }
}

struct SavedFolderMenu: View {
    let saved: SavedFolder
    let desk: LibraryDesk
    @Environment(AppModel.self) private var appModel

    var body: some View {
        Button { desk.draft = FolderDraft(saved: saved) } label: { Label("Name and Look…", glyph: .palette) }
        Divider()
        Button(role: .destructive) {
            let store = LibraryStore.shared, before = store.kept.saved
            withAnimation(Theme.Motion.standard) { store.kept.saved.removeAll { $0.id == saved.id } }
            appModel.undo.offer("Folder removed. Its pages are where they were") { store.kept.saved = before }
        } label: { Label("Remove Folder", glyph: .minus) }
    }
}

// MARK: - A page

/// A page on the shelf: its face, its name, what it says and when it was edited.
struct ShelfRow: View {
    let page: Page
    let desk: LibraryDesk
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let isChosen = desk.chosen?.contains(page.uuid)
        Button {
            guard !appModel.handsFull else { return }
            if desk.chosen != nil { withAnimation(Theme.Motion.quick) { desk.toggle(page) } } else { appModel.open(page) }
        } label: {
            HStack(spacing: Theme.Space.m) {
                if let isChosen { ChoiceMark(isOn: isChosen).transition(.move(edge: .leading).combined(with: .opacity)) }
                PageGlyph(page: page, size: 42)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                        Text(page.displayTitle).font(.jfBody.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(type.isAccessibilitySize ? 2 : 1).multilineTextAlignment(.leading)
                        if page.isFavorite { GlyphIcon(.star, size: 13, weight: 2.6).foregroundStyle(Gouache.honey.paint).accessibilityLabel(Text("Favorite")) }
                        Spacer(minLength: 4)
                        // With large letters it goes under the name, which needs the room.
                        if !type.isAccessibilitySize { date.layoutPriority(1) }
                    }
                    if type.isAccessibilitySize { date }
                    PageSays(page: page).font(.footnote).foregroundStyle(Theme.graphite)
                }
            }
            .padding(.vertical, 9)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
        .modifier(Lifted(page: page))
        .modifier(RowDrop(page: page))
        .onShelf(page, in: desk)
        .agentPlace(.folder(page.uuid))
        .modifier(SlideAway(isOn: desk.chosen == nil && PageRights(page).canMove) { desk.trash([page], PageRepository(context: modelContext), appModel) })
        .accessibilityAddTraits(isChosen == true ? .isSelected : [])
        .modifier(PageAccessibility(page: page, actions: desk.actions(modelContext, appModel)))
    }
}

extension ShelfRow {
    private var date: some View {
        Text(page.updatedAt, format: .relative(presentation: .named, unitsStyle: .narrow)).font(.footnote).foregroundStyle(Theme.graphite).lineLimit(1)
    }
}

/// The start of what a page says, fading out where the row ends.
struct PageSays: View {
    let page: Page

    var body: some View {
        if let words = page.homeSnippet {
            // As wide as the row, whatever it says.
            Text(verbatim: " ")
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) { Text(verbatim: words).lineLimit(1).fixedSize() }
                .clipped()
                .mask { HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 28) } }
        } else if page.kind == .database {
            Text("\(page.homeRowCount) rows").lineLimit(1)
        } else if let format = page.format {
            Text(format.title).lineLimit(1)
        } else {
            Text("Nothing written yet").lineLimit(1)
        }
    }
}

extension Page {
    /// Its first words, from the start of its text only.
    var homeSnippet: String? {
        guard kind != .database else { return nil }
        let lines = plainTextCache.prefix(600).split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != self.title }
        let words = lines.prefix(3).joined(separator: " · ")
        return words.isEmpty ? nil : String(words.prefix(130))
    }
}

/// Where something in hand would go by this page: above it, under it, or with it in a new folder.
private struct RowDrop: ViewModifier {
    let page: Page
    var radius: CGFloat = 16
    @Environment(AppModel.self) private var appModel

    func body(content: Content) -> some View {
        let drop = appModel.carry.drop, isBefore = drop == .before(page.uuid)
        content
            .overlay {
                if drop == .join(page.uuid) {
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.accent.opacity(0.08)).strokeBorder(Theme.accent, lineWidth: 2.5).padding(.horizontal, -8).transition(.opacity)
                } else if isBefore || drop == .after(page.uuid) {
                    Capsule().fill(Theme.accent).frame(height: 4).frame(maxHeight: .infinity, alignment: isBefore ? .top : .bottom).offset(y: isBefore ? -2 : 2).transition(.opacity)
                }
            }
    }
}

/// Slid to the left past a point, a row goes to the trash, and can come back.
private struct SlideAway: ViewModifier {
    let isOn: Bool
    let action: () -> Void
    @State private var slide: CGFloat = 0
    private static let far: CGFloat = 86

    func body(content: Content) -> some View {
        content
            .offset(x: slide)
            .background(alignment: .trailing) {
                HStack(spacing: 7) {
                    Text("Trash").font(.footnote.weight(.semibold))
                    GlyphIcon(.trash, size: 21, weight: 2)
                }
                .foregroundStyle(slide < -Self.far ? Theme.overdue : Theme.graphite)
                .scaleEffect(slide < -Self.far ? 1.08 : 0.94, anchor: .trailing)
                .opacity(min(1, Double(-slide / Self.far)))
                .animation(Theme.Motion.quick, value: slide < -Self.far)
            }
            .gesture(SidePan(isOn: isOn) { x, ended in
                if !ended {
                    slide = x > 0 ? 0 : x > -Self.far * 1.5 ? x : -Self.far * 1.5 + (x + Self.far * 1.5) * 0.3
                } else {
                    if slide < -Self.far { action() }
                    withAnimation(Theme.Motion.lively) { slide = 0 }
                }
            })
            .jfFeedback(.jfSelect, trigger: slide < -Self.far)
    }
}

/// A page as its own sheet of paper.
struct PageSheetCard: View {
    let page: Page
    let desk: LibraryDesk
    let width: CGFloat
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let isChosen = desk.chosen?.contains(page.uuid)
        Button {
            guard !appModel.handsFull else { return }
            if desk.chosen != nil { withAnimation(Theme.Motion.quick) { desk.toggle(page) } } else { appModel.open(page, from: "sheet-\(page.uuid)") }
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                PageMiniature(page: page, size: CGSize(width: width, height: width * 1.2), radius: Theme.Radius.card, scale: min(0.66, width / 300))
                    .jfShadow(.resting)
                    .overlay(alignment: .topTrailing) { if let isChosen { ChoiceMark(isOn: isChosen).padding(9) } }
                    .pageZoomSource("sheet-\(page.uuid)", radius: Theme.Radius.card)
                HStack(spacing: 9) {
                    PageGlyph(page: page, size: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(page.displayTitle).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(page.updatedAt, format: .relative(presentation: .named)).font(.caption).foregroundStyle(Theme.graphite).lineLimit(1)
                    }
                }
            }
            .contentShape(.rect)
            .opacity(isChosen == false ? 0.72 : 1)
        }
        .buttonStyle(.pressableCard)
        .modifier(Lifted(page: page))
        .modifier(RowDrop(page: page, radius: Theme.Radius.panel))
        .onShelf(page, in: desk)
        .agentPlace(.folder(page.uuid))
        .accessibilityAddTraits(isChosen == true ? .isSelected : [])
        .modifier(PageAccessibility(page: page, actions: desk.actions(modelContext, appModel)))
    }
}
