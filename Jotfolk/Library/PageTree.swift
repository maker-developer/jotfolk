import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// One level of the page tree. Rows can be dragged to reorder them among their siblings.
struct PageTree: View {
    let pages: [Page]
    let actions: PageActions
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        ForEach(pages) { page in
            PageTreeNode(page: page, actions: actions)
        }
        .onMove { source, destination in
            withAnimation {
                PageRepository(context: modelContext).reorder(pages, fromOffsets: source, toOffset: destination)
            }
        }
    }
}

/// A page row, with its subpages in a disclosure group when it has any.
struct PageTreeNode: View {
    let page: Page
    let actions: PageActions
    @Environment(AppModel.self) private var appModel

    var body: some View {
        let children = page.visibleChildren
        if children.isEmpty {
            row
        } else {
            DisclosureGroup(isExpanded: isExpanded) {
                // AnyView breaks the recursive opaque type (a tree node contains tree nodes).
                AnyView(PageTree(pages: children, actions: actions))
            } label: {
                row
            }
        }
    }

    private var row: some View {
        PageRowLabel(page: page)
            .tag(SidebarItem.page(page.uuid))
            .contextMenu { PageMenuItems(page: page, actions: actions) }
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) { actions.trash(page) } label: { Label("Move to Trash", glyph: .trash) }
            }
    }

    private var isExpanded: Binding<Bool> {
        Binding(
            get: { appModel.expandedPages.contains(page.uuid) },
            set: { expanded in
                if expanded {
                    appModel.expandedPages.insert(page.uuid)
                } else {
                    appModel.expandedPages.remove(page.uuid)
                }
            }
        )
    }
}
