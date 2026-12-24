import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// ⌘K: a sheet of glass at the top of the window to jump to any page or place, or to start a
/// page with what was typed, without the mouse. ↑ ↓ choose, Return opens, ⌘Return opens in a
/// new window, Esc closes.
struct QuickOpen: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }, sort: \Page.updatedAt, order: .reverse)
    private var pages: [Page]

    @State private var query = ""
    @State private var chosen = 0
    @FocusState private var isFocused: Bool

    /// One line of the list.
    enum Item: Identifiable, Hashable {
        case place(SidebarItem)
        case jot
        case page(Page)
        case newPage(String)

        var id: String {
            switch self {
            case .place(let item): "place-\(item)"
            case .jot: "jot"
            case .page(let page): page.uuid.uuidString
            case .newPage: "new"
            }
        }
    }

    private struct Section: Identifiable {
        let title: LocalizedStringKey
        let items: [Item]
        var id: String { items.first?.id ?? "" }
    }

    #if DEBUG
    /// Text typed in for screenshots (`-quickOpen <text>`, see RootView).
    static var debugQuery: String?
    #endif

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var sections: [Section] {
        let candidates = pages.filter { $0.kind != .row }
        if trimmed.isEmpty {
            let places: [Item] = [.place(.home), .place(.library), .place(.calendar), .jot, .place(.trash)]
            let recent = candidates.prefix(6).map(Item.page)
            return [Section(title: "Go To", items: places), Section(title: "Recent", items: Array(recent))]
        }
        let ranked = candidates
            .compactMap { page -> (Page, Int)? in
                QuickOpenMatch.score(page.displayTitle, query: trimmed).map { (page, $0) }
            }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.updatedAt > $1.0.updatedAt }
            .prefix(8)
            .map { Item.page($0.0) }
        let places = [Item.place(.home), .place(.library), .place(.calendar), .jot, .place(.trash)]
            .filter { QuickOpenMatch.score(name(of: $0), query: trimmed) != nil }
        var result: [Section] = []
        if !ranked.isEmpty { result.append(Section(title: "Pages", items: Array(ranked))) }
        if !places.isEmpty { result.append(Section(title: "Go To", items: places)) }
        result.append(Section(title: "Create", items: [.newPage(trimmed)]))
        return result
    }

    private var items: [Item] { sections.flatMap(\.items) }

    var body: some View {
        let items = items
        ZStack(alignment: .top) {
            // A breath of shade over the page; a click outside closes.
            Color.black.opacity(0.12)
                .ignoresSafeArea()
                .onTapGesture { close() }
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                field
                Divider().overlay(Theme.line)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(sections) { section in
                                Text(section.title)
                                    .font(.jfLabel)
                                    .foregroundStyle(Theme.graphite)
                                    .textCase(.uppercase)
                                    .padding(.horizontal, Theme.Space.m)
                                    .padding(.top, Theme.Space.m)
                                    .padding(.bottom, Theme.Space.xs)
                                ForEach(section.items) { item in
                                    let index = items.firstIndex(of: item) ?? 0
                                    row(item, isChosen: index == chosen)
                                        .id(item.id)
                                        .onTapGesture { open(item) }
                                        .onHover { inside in if inside { chosen = index } }
                                }
                            }
                        }
                        .padding(.horizontal, Theme.Space.s)
                        .padding(.bottom, Theme.Space.s)
                    }
                    .frame(maxHeight: 380)
                    .onChange(of: chosen) {
                        guard items.indices.contains(chosen) else { return }
                        proxy.scrollTo(items[chosen].id)
                    }
                }
                footer
            }
            .frame(maxWidth: 580)
            .background(Theme.card.opacity(0.55), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .glassEffect(.regular, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .shadow(color: .black.opacity(0.14), radius: 30, y: 12)
            .padding(.top, 72)
            .padding(.horizontal, Theme.Space.xl)
        }
        .onAppear {
            query = ""
            #if DEBUG
            if let text = Self.debugQuery {
                query = text
                Self.debugQuery = nil
            }
            #endif
            chosen = 0
            isFocused = true
        }
        .onChange(of: query) { chosen = 0 }
        .onKeyPress(.upArrow) {
            chosen = max(chosen - 1, 0)
            return .handled
        }
        .onKeyPress(.downArrow) {
            chosen = min(chosen + 1, max(items.count - 1, 0))
            return .handled
        }
        .onKeyPress(.escape) {
            close()
            return .handled
        }
        .accessibilityAddTraits(.isModal)
    }

    private var field: some View {
        HStack(spacing: Theme.Space.s) {
            GlyphIcon(.searchSoft, size: Theme.Icon.l)
                .foregroundStyle(Theme.graphite)
            TextField("Search pages or go to…", text: $query)
                .textFieldStyle(.plain)
                .font(.system(.title3))
                .foregroundStyle(Theme.ink)
                .focused($isFocused)
                .onSubmit { openChosen(inNewWindow: false) }
                .onKeyPress(.return, phases: .down) { press in
                    guard press.modifiers.contains(.command) else { return .ignored }
                    openChosen(inNewWindow: true)
                    return .handled
                }
            Text(verbatim: "esc")
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Theme.well, in: .rect(cornerRadius: Theme.Radius.small))
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m + 2)
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.l) {
            hint("↑↓", "Choose")
            hint("↩", "Open")
            if supportsMultipleWindows { hint("⌘↩", "New Window") }
            Spacer()
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.s)
        .background(Theme.paper.opacity(0.5))
    }

    private func hint(_ keys: String, _ label: LocalizedStringKey) -> some View {
        HStack(spacing: Theme.Space.xs) {
            Text(verbatim: keys).font(.jfLabel).foregroundStyle(Theme.ink2)
            Text(label).font(.jfLabel).foregroundStyle(Theme.graphite)
        }
    }

    @ViewBuilder
    private func row(_ item: Item, isChosen: Bool) -> some View {
        HStack(spacing: Theme.Space.m) {
            icon(of: item)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(name(of: item))
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if case .page(let page) = item, let path = page.pathDescription {
                    Text(path)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: Theme.Space.s)
            if let keys = shortcut(of: item) {
                Text(verbatim: keys)
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
            }
        }
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, Theme.Space.s)
        .background {
            if isChosen {
                // The chosen line sits on a wash of the ink-blue accent.
                RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .fill(Theme.accent.opacity(0.13))
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private func icon(of item: Item) -> some View {
        switch item {
        case .place(.home): GlyphIcon(.home, size: Theme.Icon.m).foregroundStyle(Theme.graphite)
        case .place(.calendar): GlyphIcon(.calendarCheck, size: Theme.Icon.m).foregroundStyle(Theme.graphite)
        case .place(.trash): GlyphIcon(.trash, size: Theme.Icon.m).foregroundStyle(Theme.graphite)
        case .place(.library), .place(.folder), .place(.smart): GlyphIcon(.notebook, size: Theme.Icon.m).foregroundStyle(Theme.graphite)
        case .place(.page): GlyphIcon(.file, size: Theme.Icon.m).foregroundStyle(Theme.graphite)
        case .jot: AgentCursor(Crew.shared.front.look, size: Theme.Icon.m + 2, hasShadow: false)
        case .page(let page): PageGlyph(page: page, size: Theme.Icon.m).foregroundStyle(Theme.graphite)
        case .newPage: GlyphIcon(.plus, size: Theme.Icon.m).foregroundStyle(Theme.accent)
        }
    }

    private func name(of item: Item) -> String {
        switch item {
        case .place(.home): String(localized: "Home")
        case .place(.calendar): String(localized: "Calendar")
        case .place(.trash): String(localized: "Trash")
        case .place(.library): String(localized: "Projects")
        case .place(.page), .place(.folder), .place(.smart): ""
        case .jot: Crew.shared.front.name
        case .page(let page): page.displayTitle
        case .newPage(let title): String(localized: "New Project “\(title)”")
        }
    }

    private func shortcut(of item: Item) -> String? {
        switch item {
        case .place(.home): "⌘1"
        case .place(.calendar): "⌘2"
        case .place(.trash): "⌘3"
        case .jot: "⌘J"
        default: nil
        }
    }

    private func openChosen(inNewWindow: Bool) {
        let items = items
        guard items.indices.contains(chosen) else { return }
        open(items[chosen], inNewWindow: inNewWindow)
    }

    private func open(_ item: Item, inNewWindow: Bool = false) {
        close()
        switch item {
        case .place(let place):
            appModel.go(to: place)
        case .jot:
            appModel.openJot()
        case .page(let page):
            if inNewWindow, supportsMultipleWindows {
                openWindow(value: WindowTarget(pageID: page.uuid))
            } else {
                appModel.open(page)
            }
        case .newPage(let title):
            let page = PageRepository(context: modelContext).createPage(title: title)
            if inNewWindow, supportsMultipleWindows {
                openWindow(value: WindowTarget(pageID: page.uuid))
            } else {
                appModel.open(page)
            }
        }
    }

    private func close() {
        appModel.isQuickOpenPresented = false
    }
}
