import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The page tree, as list rows: each page, then its subpages (indented) when it's open. The
/// arrow that opens it is a Glyphfolk chevron, not the system's. Rows can be dragged to reorder
/// them among their siblings.
struct PageTree: View {
    let pages: [Page]
    let actions: PageActions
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
        ForEach(nodes) { node in
            PageTreeRow(node: node, actions: actions)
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
        // What others shared stays where its owner put it.
        let siblings = nodes.indices.filter { nodes[$0].depth == moved.depth && nodes[$0].page.parent?.uuid == parent && !PageRights.isSharedRoot(nodes[$0].page) }
        guard let fromIndex = siblings.firstIndex(of: from) else { return }
        let toIndex = siblings.filter { $0 < destination }.count
        withAnimation {
            PageRepository(context: modelContext).reorder(
                siblings.map { nodes[$0].page }, fromOffsets: IndexSet(integer: fromIndex), toOffset: toIndex
            )
        }
    }
}

/// One page of the tree: indented by its level, with an arrow when it has subpages.
private struct PageTreeRow: View {
    let node: PageTree.Node
    let actions: PageActions
    @Environment(AppModel.self) private var appModel

    private var isExpanded: Bool { appModel.expandedPages.contains(node.page.uuid) }
    /// The share that starts at this page, if it's shared.
    private var share: ShareInfo? {
        AccountSpaces.shared.current?.sync.shares.first { $0.rootPage == node.page.uuid }
    }

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            PageRowLabel(page: node.page)
            Spacer(minLength: 0)
            // Pages this account shares say so, quietly.
            if let share, share.isMine {
                GlyphIcon(.users, size: Theme.Icon.s)
                    .foregroundStyle(Theme.graphite)
                    .accessibilityLabel(Text("Shared"))
            }
            if node.hasChildren {
                Button {
                    withAnimation(Theme.Motion.quick) {
                        if isExpanded {
                            appModel.expandedPages.remove(node.page.uuid)
                        } else {
                            appModel.expandedPages.insert(node.page.uuid)
                        }
                    }
                } label: {
                    GlyphIcon(.chevronRight, size: Theme.Icon.s)
                        .foregroundStyle(Theme.graphite)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(isExpanded ? Text("Collapse") : Text("Expand"))
            }
        }
        .padding(.leading, CGFloat(node.depth) * Theme.Space.l)
        .tag(node.page.isFolder ? SidebarItem.folder(node.page.uuid) : .page(node.page.uuid))
        .contextMenu { PageMenuItems(page: node.page, actions: actions) }
        .swipeActions(edge: .trailing) {
            // The top of a page others shared is left from Share, not trashed; and pages
            // this account can only look at stay.
            let inShare = AccountSpaces.shared.current?.sync.share(of: node.page)
            if inShare.map({ $0.role.canEdit && ($0.isMine || $0.rootPage != node.page.uuid) }) ?? true {
                Button(role: .destructive) { actions.trash(node.page) } label: { Label("Move to Trash", glyph: .trash) }
            }
        }
    }
}
