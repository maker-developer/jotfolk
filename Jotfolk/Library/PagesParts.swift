import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The pieces of the Pages tab (`PagesView`), in the look of the assistant's drawer: plain gray
// headings, each page as a quiet row with its icon on paper and no lines between rows, fine ink
// guides down the tree of subpages, a peek at a page on a long press, and the trash at the foot.

// MARK: - Metrics

enum PagesRowMetrics {
    /// Each level of subpages starts this much further in.
    static let indent: CGFloat = 22
    static let insets = EdgeInsets(top: 7, leading: Theme.Space.m + Theme.Space.xxs, bottom: 7, trailing: Theme.Space.s)

    static func badge(depth: Int) -> CGFloat { depth == 0 ? 30 : 26 }
    static func radius(depth: Int) -> CGFloat { depth == 0 ? 9 : 8 }

    /// Where a row's words start, for lines and rows elsewhere that line up with them.
    static func textInset(depth: Int) -> CGFloat {
        CGFloat(depth) * indent + badge(depth: depth) + Theme.Space.m
    }

    /// Where the guide of a level runs: down the middle of that level's icons.
    static func guide(level: Int) -> CGFloat {
        CGFloat(level) * indent + badge(depth: level) / 2
    }
}

// MARK: - Order

/// How the pages are ordered, at every level of the tree. Chosen from the menu at the top.
enum PagesSort: String, CaseIterable, Identifiable {
    /// As they were dragged; the only order in which they can be dragged.
    case manual
    case title
    case edited

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .manual: "Manual"
        case .title: "Name"
        case .edited: "Last Edited"
        }
    }

    var symbol: String {
        switch self {
        case .manual: "hand.point.up.left"
        case .title: "textformat"
        case .edited: "clock"
        }
    }

    func sorted(_ pages: [Page]) -> [Page] {
        switch self {
        case .manual: pages.sorted(by: Page.siblingOrder)
        case .title: pages.sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
        case .edited: pages.sorted { $0.updatedAt > $1.updatedAt }
        }
    }
}

// MARK: - Row

/// What a page row says under its title.
enum PagesRowLine {
    /// When it was last edited.
    case edited
    /// Where it lives ("Universidad › Anatomía"), or when it was edited for a top-level page.
    case path
    /// Who shared it with this account.
    case owner(String)
    /// The words around a match in the page's text, the match in ink.
    case snippet(AttributedString)
    /// Nothing: just the title, as the page tree and Favorites show it.
    case none

    var hasSubtitle: Bool {
        if case .none = self { return false }
        return true
    }
}

// MARK: - Headings

/// A heading over a group of rows, plain and gray, like the drawer's "Pinned" and "Today".
struct PagesSectionLabel: View {
    let title: Text

    init(_ title: LocalizedStringKey) {
        self.title = Text(title)
    }

    init(_ title: Text) {
        self.title = title
    }

    var body: some View {
        title
            .font(.jfSecondary)
            .foregroundStyle(Theme.graphite)
            .textCase(nil)
            .padding(.top, Theme.Space.s)
            .contentTransition(.numericText())
            .accessibilityAddTraits(.isHeader)
    }
}

/// A page as a row: its icon on paper, its title and, where it helps, one quiet line under it.
/// Subpages sit further in, with fine guides running down from the page they belong to.
struct PagesRow<Trailing: View>: View {
    let page: Page
    var depth = 0
    var line: PagesRowLine = .edited
    /// Words searched for, set in ink in the title.
    var highlight: String?
    private let trailing: Trailing

    init(page: Page, depth: Int = 0, line: PagesRowLine = .edited, highlight: String? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.page = page
        self.depth = depth
        self.line = line
        self.highlight = highlight
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            PageBadge(page: page, size: PagesRowMetrics.badge(depth: depth), radius: PagesRowMetrics.radius(depth: depth), plain: true)
            VStack(alignment: .leading, spacing: 1) {
                title
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if line.hasSubtitle {
                    subtitle
                        .font(.footnote)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: Theme.Space.s)
            trailing
        }
        .padding(.leading, CGFloat(depth) * PagesRowMetrics.indent)
        // One line comes out as tall as a row of the drawer.
        .frame(minHeight: line.hasSubtitle ? 38 : 32)
        .background(alignment: .leading) {
            if depth > 0 { PagesTreeGuides(depth: depth) }
        }
        .contentShape(.rect)
    }

    private var title: Text {
        if let highlight, !highlight.isEmpty {
            return Text(SearchHighlight.marked(page.displayTitle, query: highlight))
        }
        return Text(page.displayTitle)
    }

    private var edited: Text {
        Text("Edited \(page.updatedAt, format: .relative(presentation: .named))")
    }

    private var subtitle: Text {
        switch line {
        case .edited:
            edited
        case .path:
            if let path = page.pathDescription { Text(verbatim: path) } else { edited }
        case .owner(let name):
            name.isEmpty ? edited : Text("Shared by \(name)")
        case .snippet(let words):
            Text(words)
        case .none:
            Text(verbatim: "")
        }
    }
}

extension PagesRow where Trailing == EmptyView {
    init(page: Page, depth: Int = 0, line: PagesRowLine = .edited, highlight: String? = nil) {
        self.init(page: page, depth: depth, line: line, highlight: highlight) { EmptyView() }
    }
}

/// Fine ink lines down the middle of each level's icons, through the gaps between rows, so a
/// page's subpages read as hanging from it.
struct PagesTreeGuides: View {
    let depth: Int

    var body: some View {
        Canvas { context, size in
            for level in 0..<depth {
                let x = PagesRowMetrics.guide(level: level)
                let line = Path(CGRect(x: x - 0.5, y: 0, width: 1, height: size.height))
                context.fill(line, with: .color(Theme.line))
            }
        }
        // Through the row's own spacing, so the lines run on from row to row.
        .padding(.vertical, -PagesRowMetrics.insets.top)
        .accessibilityHidden(true)
    }
}

// MARK: - Search

/// Searched words set in ink and bold: in a title, and in the few words around the first match
/// in a page's text.
enum SearchHighlight {
    static func marked(_ text: String, query: String) -> AttributedString {
        var result = AttributedString(text)
        mark(&result, in: text, query: query)
        return result
    }

    /// The words around the first match in `text` on one line, or nil when it isn't there.
    static func snippet(_ text: String, query: String) -> AttributedString? {
        // Blocks run on in one line, a dot between them.
        let flat = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " · ")
        guard let found = flat.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) else { return nil }
        // A few words before the match, starting at a word.
        var start = flat.index(found.lowerBound, offsetBy: -26, limitedBy: flat.startIndex) ?? flat.startIndex
        if start > flat.startIndex, let space = flat[start..<found.lowerBound].firstIndex(of: " ") {
            start = flat.index(after: space)
        }
        let end = flat.index(found.upperBound, offsetBy: 90, limitedBy: flat.endIndex) ?? flat.endIndex
        var piece = String(flat[start..<end]).trimmingCharacters(in: .whitespaces)
        if start > flat.startIndex { piece = "…" + piece }
        return marked(piece, query: query)
    }

    private static func mark(_ string: inout AttributedString, in text: String, query: String) {
        guard !query.isEmpty else { return }
        var from = text.startIndex
        while from < text.endIndex,
              let found = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex) {
            if let lower = AttributedString.Index(found.lowerBound, within: string),
               let upper = AttributedString.Index(found.upperBound, within: string) {
                string[lower..<upper].inlinePresentationIntent = .stronglyEmphasized
                string[lower..<upper].foregroundColor = Theme.ink
            }
            from = found.upperBound
        }
    }
}

// MARK: - Tree

/// The page tree as rows: each page, then its subpages (further in, with smaller badges and
/// ink guides) when it's open. In the manual order rows can be dragged among their siblings.
struct PagesTree: View {
    let pages: [Page]
    let actions: PageActions
    var sort: PagesSort = .manual
    /// Shared pages say who shared them, under the title.
    var showsOwner = false
    /// Where the rows' arrival starts, after what comes above them.
    var arrival = 0

    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    struct Node: Identifiable {
        let page: Page
        let depth: Int
        let children: Int
        var id: UUID { page.uuid }
    }

    /// The pages to show, in order: open pages are followed by their subpages.
    private var nodes: [Node] {
        var result: [Node] = []
        func add(_ pages: [Page], depth: Int) {
            for page in pages {
                let children = page.visibleChildren
                result.append(Node(page: page, depth: depth, children: children.count))
                if !children.isEmpty, appModel.expandedPages.contains(page.uuid) {
                    add(sort.sorted(children), depth: depth + 1)
                }
            }
        }
        add(pages, depth: 0)
        return result
    }

    var body: some View {
        let nodes = nodes
        ForEach(Array(nodes.enumerated()), id: \.element.id) { index, node in
            PagesTreeRow(node: node, actions: actions, showsOwner: showsOwner, arrival: arrival + index)
        }
        .onMove(perform: sort == .manual ? { source, destination in move(nodes, from: source, to: destination) } : nil)
    }

    /// A row dropped somewhere in the list goes to that place among its own siblings.
    private func move(_ nodes: [Node], from source: IndexSet, to destination: Int) {
        guard let from = source.first else { return }
        let moved = nodes[from]
        let parent = moved.page.parent?.uuid
        let siblings = nodes.indices.filter { nodes[$0].depth == moved.depth && nodes[$0].page.parent?.uuid == parent }
        guard let fromIndex = siblings.firstIndex(of: from) else { return }
        let toIndex = siblings.filter { $0 < destination }.count
        withAnimation {
            PageRepository(context: modelContext).reorder(
                siblings.map { nodes[$0].page }, fromOffsets: IndexSet(integer: fromIndex), toOffset: toIndex
            )
        }
    }
}

/// One page of the tree, with its menu and peek, its swipes and, when it has subpages, how many
/// and the chevron that opens them.
private struct PagesTreeRow: View {
    let node: PagesTree.Node
    let actions: PageActions
    let showsOwner: Bool
    let arrival: Int
    @Environment(AppModel.self) private var appModel

    private var page: Page { node.page }
    private var isExpanded: Bool { appModel.expandedPages.contains(page.uuid) }

    /// The shared page this one is in, if any.
    private var share: ShareInfo? { AccountSpaces.shared.current?.sync.share(of: page) }

    var body: some View {
        let share = share
        let startsShare = share?.rootPage == page.uuid
        // The top of a page someone shared with this account stays where its owner put it.
        let isSharedRoot = startsShare && share?.isMine == false
        let line: PagesRowLine = showsOwner && node.depth == 0 && isSharedRoot ? .owner(share?.ownerName ?? "") : .none
        // A share that starts at this very page, as the old tree showed it.
        let ownShare = AccountSpaces.shared.current?.sync.shares.first { $0.rootPage == page.uuid }

        PagesRow(page: page, depth: node.depth, line: line) {
            HStack(spacing: Theme.Space.xs) {
                // Pages this account shares say so, quietly.
                if let ownShare, ownShare.isMine {
                    Image(systemName: "person.2")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.graphite)
                        .accessibilityLabel(Text("Shared"))
                }
                if node.children > 0 {
                    disclosure
                }
            }
        }
        .jfArrival(arrival)
        .tag(SidebarItem.page(page.uuid))
        .listRowBackground(Color.clear)
        .listRowInsets(PagesRowMetrics.insets)
        .listRowSeparator(.hidden)
        .contextMenu { PageMenuItems(page: page, actions: actions) } preview: { PagePeek(page: page) }
        .swipeActions(edge: .trailing) {
            // The top of a page others shared is left from Share, not trashed; and pages
            // this account can only look at stay.
            if share.map({ $0.role.canEdit && ($0.isMine || $0.rootPage != page.uuid) }) ?? true {
                Button(role: .destructive) { actions.trash(page) } label: { Label("Move to Trash", systemImage: "trash") }
            }
        }
        .swipeActions(edge: .leading) {
            if !isSharedRoot {
                Button { actions.toggleFavorite(page) } label: {
                    Label(page.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                          systemImage: page.isFavorite ? "star.slash" : "star")
                }
                .tint(Theme.accent)
            }
        }
    }

    /// How many subpages, while they're folded away, and the chevron that turns as they open.
    private var disclosure: some View {
        Button {
            withAnimation(Theme.Motion.standard) {
                if isExpanded {
                    appModel.expandedPages.remove(page.uuid)
                } else {
                    appModel.expandedPages.insert(page.uuid)
                }
            }
        } label: {
            HStack(spacing: Theme.Space.xs) {
                if !isExpanded {
                    Text(node.children, format: .number)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.graphite.opacity(0.8))
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.graphite)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .frame(minWidth: 32, minHeight: 36, alignment: .trailing)
            .padding(.trailing, Theme.Space.xs)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .jfFeedback(.jfSelect, trigger: isExpanded)
        .accessibilityLabel(isExpanded ? Text("Collapse") : Text("Expand"))
        .accessibilityValue(Text("\(node.children) subpages"))
    }
}

// MARK: - Peek

/// A page seen without opening it, from a long press: its icon, name and when it was edited,
/// then the start of what it says, fading out at the foot.
struct PagePeek: View {
    let page: Page

    private var excerpt: String {
        String(page.plainTextCache.prefix(700)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        let excerpt = excerpt
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                PageBadge(page: page, size: 38, radius: 11, plain: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(page.displayTitle)
                        .font(.jfBody.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                    Text("Edited \(page.updatedAt, format: .relative(presentation: .named))")
                        .font(.footnote)
                        .foregroundStyle(Theme.graphite)
                }
            }
            if excerpt.isEmpty {
                Text("Nothing written yet")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
            } else {
                Text(verbatim: excerpt)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.ink2)
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .mask {
                        LinearGradient(stops: [.init(color: .black, location: 0.65), .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
            }
        }
        .padding(Theme.Space.l)
        .frame(width: 320, height: excerpt.isEmpty ? 116 : 320, alignment: .topLeading)
        .background(Theme.page)
    }
}

// MARK: - Trash

/// The trash, at the foot of the list, with how many pages wait in it.
struct PagesTrashRow: View {
    var count = 0

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            RoundedRectangle(cornerRadius: PagesRowMetrics.radius(depth: 0), style: .continuous)
                .fill(Theme.paper)
                .frame(width: PagesRowMetrics.badge(depth: 0), height: PagesRowMetrics.badge(depth: 0))
                .overlay {
                    Image(systemName: "trash")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.ink2)
                }
                .accessibilityHidden(true)
            Text("Trash")
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
            Spacer(minLength: Theme.Space.s)
            if count > 0 {
                Text(count, format: .number)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.graphite.opacity(0.8))
                    .contentTransition(.numericText(value: Double(count)))
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.graphite.opacity(0.6))
                .padding(.trailing, Theme.Space.s)
        }
        .frame(minHeight: 32)
        .contentShape(.rect)
    }
}

// MARK: - Empty

/// Before the first page: the desk in ink and watercolor, a short note and a quiet way to start
/// one. The + in the tab bar starts one too, so the button doesn't need to shout.
struct PagesEmptyState: View {
    let newPage: () -> Void

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            EmptyPagesInk(width: 260)
                .padding(.bottom, Theme.Space.xs)
            Text("Nothing here yet")
                .font(.jfHeading3)
                .foregroundStyle(Theme.ink)
            Text("Start with a new page.")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            Button(action: newPage) {
                Text("New Page")
                    .font(.jfBody.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Theme.Space.l + Theme.Space.xs)
                    .frame(height: Theme.Control.touch)
                    .background(Theme.paper, in: .capsule)
            }
            .buttonStyle(.pressable)
            .padding(.top, Theme.Space.m)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.xxl)
        .jfArrival(0)
    }
}
