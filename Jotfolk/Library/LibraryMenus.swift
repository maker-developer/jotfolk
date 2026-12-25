import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// What floats by a folder or a page when it's held: what's in it, risen out of it, and a sheet of
// glass with what can be done. And the menu of the shelf itself, held where there's nothing.

/// A folder open in the air, its first pages risen out of it to be read and opened.
struct FolderFan: View {
    let folder: Page
    let inside: [Page]
    /// How wide it is on its shelf.
    let start: CGFloat
    let floating: FloatingMenu
    let open: (Page) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isOpen = floating.isOpen, shown = Array(inside.prefix(4))
        let width: CGFloat = isOpen ? 236 : start
        ZStack(alignment: .bottom) {
            if shown.isEmpty || !isOpen {
                FolderStanding(folder: folder, width: width, open: isOpen ? 0.7 : 0, showsRibbon: true, hasGround: false, inside: inside)
            } else {
                FolderStanding(folder: folder, width: width, open: 0.8, part: .back, hasGround: false, inside: inside)
            }
            if !shown.isEmpty {
                ForEach(Array(shown.enumerated()), id: \.element.uuid) { index, page in
                    let away = CGFloat(index) - CGFloat(shown.count - 1) / 2
                    Button { open(page) } label: { FanSheet(page: page) }
                        .buttonStyle(.pressable)
                        .rotationEffect(.degrees(isOpen || reduceMotion ? Double(away) * 4 : 0), anchor: .bottom)
                        .offset(x: isOpen || reduceMotion ? away * 66 : 0, y: isOpen || reduceMotion ? -width * 0.42 + abs(away) * 7 : 0)
                        .scaleEffect(isOpen || reduceMotion ? 1 : 0.5, anchor: .bottom)
                        .opacity(isOpen ? 1 : 0)
                        .animation(reduceMotion ? Theme.Motion.quick : Theme.Motion.lively.delay(isOpen ? Double(index) * 0.03 : 0), value: isOpen)
                }
                if isOpen { FolderStanding(folder: folder, width: width, open: 0.8, part: .front, showsRibbon: true, hasGround: false, inside: inside).allowsHitTesting(false) }
            }
        }
        .frame(width: isOpen ? 322 : start, height: isOpen ? (shown.isEmpty ? 200 : 240) : start * FolderPicture.ratio, alignment: .bottom)
    }
}

/// One of its pages, large enough to read its name.
private struct FanSheet: View {
    let page: Page
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 50, y: size.width / 50)
            PaperPainter.draw(&context, FolderPapers.shared.paper(page), at: CGPoint(x: 25, y: 2), degrees: 0, isLead: true, isDark: scheme == .dark, titleLines: 3)
        }
        .frame(width: 96, height: 121)
        .contentShape(.rect)
        .accessibilityLabel(Text(page.displayTitle))
    }
}

/// A row that becomes the page itself, small.
struct PageLift: View {
    let page: Page
    let start: CGSize
    let floating: FloatingMenu

    var body: some View {
        let isOpen = floating.isOpen, size = CGSize(width: 214, height: 250)
        ZStack(alignment: .topLeading) {
            PageMiniature(page: page, size: size, radius: Theme.Radius.panel, scale: 0.66)
                .opacity(isOpen ? 1 : 0)
                .scaleEffect(isOpen ? 1 : 0.5, anchor: .topLeading)
            HStack(spacing: Theme.Space.m) {
                PageGlyph(page: page, size: 40)
                Text(page.displayTitle).font(.jfBody.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
            }
            .frame(width: start.width, height: start.height, alignment: .leading)
            .opacity(isOpen ? 0 : 1)
        }
        .frame(width: isOpen ? size.width : start.width, height: isOpen ? size.height : start.height, alignment: .topLeading)
    }
}

/// What can be done with a page or a folder: the four things done most, its paint, and the rest.
struct PageMenuPanel: View {
    let page: Page
    let isFolder: Bool
    let desk: LibraryDesk
    let actions: PageActions
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @Environment(\.closeFloatingMenu) private var close
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    var body: some View {
        let rights = PageRights(page)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if rights.canEdit {
                    tile("New Inside", .plus) { actions.newSubpage(page) }
                    tile("Rename", .pencil) { actions.rename(page) }
                }
                if rights.canMove { tile("Favorite", page.isFavorite ? .starOff : .star) { actions.toggleFavorite(page) } }
                if rights.canEdit { tile("Look", .palette) { actions.look?(page) } }
            }
            .padding(.bottom, 4)
            if rights.canEdit, isFolder {
                ScrollView(.horizontal) {
                    PaintRow(paint: Binding(get: { page.gouache.rawValue }, set: { if let paint = Gouache(named: $0) { desk.paint([page], paint, PageRepository(context: modelContext), appModel) } }), hasPaper: false)
                        .padding(.horizontal, 4)
                }
                .scrollIndicators(.hidden)
                .clipShape(.rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            }
            if isFolder { FloatingMenuRow(title: "Open as Page", glyph: .fileText) { appModel.open(page) } }
            if supportsMultipleWindows { FloatingMenuRow(title: "Open in New Window", glyph: .windowPlus) { openWindow(value: WindowTarget(pageID: page.uuid)) } }
            if isFolder, rights.canEdit { FloatingMenuRow(title: "New Folder Inside", glyph: .folder) { actions.newFolder?(page) } }
            if rights.canMove { FloatingMenuRow(title: "Move To…", glyph: .cornerDownRight) { actions.move(page) } }
            if rights.canEdit, page.kind == .document { FloatingMenuRow(title: "Duplicate", glyph: .duplicate) { actions.duplicate(page) } }
            FloatingMenuRow(title: "Export…", glyph: .upload) { actions.export?(page) }
            FloatingMenuRow(title: "Choose Several", glyph: .checkCircle) { withAnimation(Theme.Motion.standard) { desk.chosen = [page.uuid] } }
            if rights.canMove {
                FloatingMenuRow(title: "Move to Trash", glyph: .trash, isDestructive: true) { actions.trash(page) }
            } else if rights.canEdit || PageRights.isSharedRoot(page), let leave = actions.leave {
                FloatingMenuRow(title: "Leave Project", glyph: .logOut, isDestructive: true) { leave(page) }
            }
        }
        .padding(10)
    }

    private func tile(_ title: LocalizedStringKey, _ glyph: Glyph, action: @escaping () -> Void) -> some View {
        FloatingMenuTile(title: title, glyph: glyph) { close(action) }
    }
}

/// A square of a floating menu, for what's done most.
struct FloatingMenuTile: View {
    let title: LocalizedStringKey
    let glyph: Glyph
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                GlyphIcon(glyph, size: 23, weight: GlyphStroke.control)
                Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(isOn ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(isOn ? Theme.accent : Theme.ink.opacity(0.06), in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// How this place is seen, and what can be made in it: held where there's nothing.
struct ShelfMenuPanel: View {
    let place: Page?
    let desk: LibraryDesk
    var isFixed = false
    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let view = LibraryStore.shared.binding(place?.uuid)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ForEach(LibraryView.Size.allCases, id: \.self) { size in
                    FloatingMenuTile(title: size.title, glyph: .folder, isOn: view.wrappedValue.size == size) { view.wrappedValue.size = size }
                }
            }
            .padding(.bottom, 6)
            HStack(spacing: 6) {
                FloatingMenuTile(title: "Rows", glyph: .list, isOn: !view.wrappedValue.showsSheets) { view.wrappedValue.showsSheets = false }
                FloatingMenuTile(title: "Page Sheets", glyph: .grid, isOn: view.wrappedValue.showsSheets) { view.wrappedValue.showsSheets = true }
            }
            .padding(.bottom, 4)
            ForEach(ProjectsSort.allCases) { sort in
                Button { if view.wrappedValue.order == sort { view.wrappedValue.isReversed.toggle() } else { view.wrappedValue.order = sort; view.wrappedValue.isReversed = false } } label: {
                    HStack(spacing: 16) {
                        GlyphIcon(sort.glyph, size: 23, weight: GlyphStroke.control)
                        Text(sort.title).font(.body)
                        Spacer(minLength: 0)
                        if view.wrappedValue.order == sort { GlyphIcon(sort == .manual ? .check : view.wrappedValue.isReversed ? .arrowUp : .arrowDown, size: 18, weight: 2.4).foregroundStyle(Theme.accent) }
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 42)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressableRow)
                .accessibilityAddTraits(view.wrappedValue.order == sort ? .isSelected : [])
            }
            if !isFixed, place.map({ PageRights($0).canEdit }) ?? true {
                Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 14).padding(.vertical, 4)
                FloatingMenuRow(title: "New Folder…", glyph: .folder) { desk.draft = FolderDraft(parent: place) }
                FloatingMenuRow(title: "New Page", glyph: .fileText) { appModel.open(PageRepository(context: modelContext).createPage(parent: place)) }
            }
            FloatingMenuRow(title: "Choose Several", glyph: .checkCircle) { withAnimation(Theme.Motion.standard) { desk.chosen = [] } }
        }
        .padding(10)
        .jfFeedback(.jfSelect, trigger: view.wrappedValue)
    }
}

extension LibraryView.Size {
    var title: LocalizedStringKey {
        switch self {
        case .small: "Small"
        case .normal: "Medium"
        case .large: "Large"
        }
    }
}

/// The same choices in the menu of the bar.
struct ShelfViewMenu: View {
    let place: UUID?

    var body: some View {
        let view = LibraryStore.shared.binding(place)
        Picker(selection: view.size) { ForEach(LibraryView.Size.allCases, id: \.self) { Text($0.title).tag($0) } } label: { Label("Folder Size", glyph: .resize) }.pickerStyle(.menu)
        Picker(selection: view.order) { ForEach(ProjectsSort.allCases) { Label($0.title, glyph: $0.glyph).tag($0) } } label: { Label("Sort By", glyph: .sort) }.pickerStyle(.menu)
        if view.wrappedValue.order != .manual { Toggle(isOn: view.isReversed) { Label("Reverse Order", glyph: .sortDesc) } }
        Toggle(isOn: view.showsSheets) { Label("Pages as Sheets", glyph: .grid) }
    }
}
