import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The pieces of the Pages tab (`PagesView`), in the look of Jot's conversations drawer: plain
// gray headings, each page as a quiet row with its icon on paper, and the trash at the foot.

// MARK: - Metrics

enum PagesRowMetrics {
    /// Each level of subpages starts this much further in.
    static let indent: CGFloat = 22
    static let insets = EdgeInsets(top: 7, leading: Theme.Space.m + Theme.Space.xxs, bottom: 7, trailing: Theme.Space.s)

    static func badge(depth: Int) -> CGFloat { depth == 0 ? 30 : 26 }
    static func radius(depth: Int) -> CGFloat { depth == 0 ? 9 : 8 }

    /// Where a row's words start, so the hairline between rows starts there too.
    static func textInset(depth: Int) -> CGFloat {
        CGFloat(depth) * indent + badge(depth: depth) + Theme.Space.m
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
    /// Nothing: just the title, as the page tree and Favorites show it.
    case none

    var hasSubtitle: Bool {
        if case .none = self { return false }
        return true
    }
}

// MARK: - Headings

/// A heading over a group of rows, plain and gray, like the drawer's "Pinned Conversations" and
/// "Today".
struct PagesSectionLabel: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.jfSecondary)
            .foregroundStyle(Theme.graphite)
            .textCase(nil)
            .padding(.top, Theme.Space.s)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A page as a row: its icon on paper, its title and, where it helps, one quiet line under it.
struct PagesRow<Trailing: View>: View {
    let page: Page
    var depth = 0
    var line: PagesRowLine = .edited
    private let trailing: Trailing

    init(page: Page, depth: Int = 0, line: PagesRowLine = .edited, @ViewBuilder trailing: () -> Trailing) {
        self.page = page
        self.depth = depth
        self.line = line
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            PageBadge(page: page, size: PagesRowMetrics.badge(depth: depth), radius: PagesRowMetrics.radius(depth: depth), plain: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(page.displayTitle)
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
        .contentShape(.rect)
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
        case .none:
            Text(verbatim: "")
        }
    }
}

extension PagesRow where Trailing == EmptyView {
    init(page: Page, depth: Int = 0, line: PagesRowLine = .edited) {
        self.init(page: page, depth: depth, line: line) { EmptyView() }
    }
}

// MARK: - Tree

/// The page tree as rows of one card: each page, then its subpages (further in, with smaller
/// badges) when it's open. Rows can be dragged to reorder them among their siblings.
struct PagesTree: View {
    let pages: [Page]
    let actions: PageActions
    /// Shared pages say who shared them, under the title.
    var showsOwner = false
    /// Where the rows' arrival starts, after what comes above them.
    var arrival = 0

    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel

    struct Node: Identifiable {
        let page: Page
        let depth: Int
        let hasChildren: Bool
        var id: UUID { page.uuid }
    }

    /// The pages to show, in order: open pages are followed by their subpages.
    private var nodes: [Node] {
        var result: [Node] = []
        func add(_ pages: [Page], depth: Int) {
            for page in pages {
                let children = page.visibleChildren
                result.append(Node(page: page, depth: depth, hasChildren: !children.isEmpty))
                if !children.isEmpty, appModel.expandedPages.contains(page.uuid) {
                    add(children, depth: depth + 1)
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
        .onMove { source, destination in
            move(nodes, from: source, to: destination)
        }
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

/// One page of the tree, with its menu, its swipes and, when it has subpages, the arrow that
/// opens them.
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
        let separatorInset = PagesRowMetrics.textInset(depth: node.depth)
        // A share that starts at this very page, as the old tree showed it.
        let ownShare = AccountSpaces.shared.current?.sync.shares.first { $0.rootPage == page.uuid }

        PagesRow(page: page, depth: node.depth, line: line) {
            HStack(spacing: Theme.Space.xxs) {
                // Pages this account shares say so, quietly.
                if let ownShare, ownShare.isMine {
                    GlyphIcon(.users, size: Theme.Icon.s)
                        .foregroundStyle(Theme.graphite)
                        .accessibilityLabel(Text("Shared"))
                }
                if node.hasChildren {
                    Button {
                        withAnimation(Theme.Motion.quick) {
                            if isExpanded {
                                appModel.expandedPages.remove(page.uuid)
                            } else {
                                appModel.expandedPages.insert(page.uuid)
                            }
                        }
                    } label: {
                        GlyphIcon(.chevronRight, size: Theme.Icon.s)
                            .foregroundStyle(Theme.graphite)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .frame(width: 32, height: 36)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(isExpanded ? Text("Collapse") : Text("Expand"))
                }
            }
        }
        .jfArrival(arrival)
        .tag(SidebarItem.page(page.uuid))
        .listRowBackground(Color.clear)
        .listRowInsets(PagesRowMetrics.insets)
        .alignmentGuide(.listRowSeparatorLeading) { _ in separatorInset }
        .contextMenu { PageMenuItems(page: page, actions: actions) }
        .swipeActions(edge: .trailing) {
            // The top of a page others shared is left from Share, not trashed; and pages
            // this account can only look at stay.
            if share.map({ $0.role.canEdit && ($0.isMine || $0.rootPage != page.uuid) }) ?? true {
                Button(role: .destructive) { actions.trash(page) } label: { Label("Move to Trash", glyph: .trash) }
            }
        }
        .swipeActions(edge: .leading) {
            if !isSharedRoot {
                Button { actions.toggleFavorite(page) } label: {
                    Label(page.isFavorite ? "Remove from Favorites" : "Add to Favorites", glyph: .star)
                }
                .tint(Theme.accent)
            }
        }
    }
}

// MARK: - Trash

/// The trash, at the foot of the list.
struct PagesTrashRow: View {
    var body: some View {
        HStack(spacing: Theme.Space.m) {
            RoundedRectangle(cornerRadius: PagesRowMetrics.radius(depth: 0), style: .continuous)
                .fill(Theme.paper)
                .frame(width: PagesRowMetrics.badge(depth: 0), height: PagesRowMetrics.badge(depth: 0))
                .overlay {
                    GlyphIcon(.trash, size: Theme.Icon.s + 1)
                        .foregroundStyle(Theme.ink2)
                }
                .accessibilityHidden(true)
            Text("Trash")
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
            Spacer(minLength: Theme.Space.s)
            GlyphIcon(.chevronRight, size: Theme.Icon.s)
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
