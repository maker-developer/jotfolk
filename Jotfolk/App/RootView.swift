import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// Sidebar plus detail. Collapses to a navigation stack on iPhone.
struct RootView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        @Bindable var appModel = appModel
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 340)
        } detail: {
            detail
        }
        .tint(Theme.accent)
        .onChange(of: appModel.newPageRequest) {
            let page = PageRepository(context: modelContext).createPage()
            appModel.open(page)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch appModel.selection {
        case .home, nil:
            HomeView()
        case .trash:
            TrashView()
        case .page(let id):
            PageDetail(id: id)
                .id(id)
        }
    }
}

/// Looks up the selected page and shows it, or an empty state if it no longer exists.
private struct PageDetail: View {
    @Query private var matches: [Page]

    init(id: UUID) {
        _matches = Query(filter: #Predicate<Page> { $0.uuid == id })
    }

    var body: some View {
        if let page = matches.first, page.trashedAt == nil {
            PageView(page: page)
        } else {
            ContentUnavailableView {
                Label {
                    Text("Page not found")
                } icon: {
                    GlyphIcon(.file, size: 32)
                }
            } description: {
                Text("It may have been moved to the trash.")
            }
            .foregroundStyle(Theme.graphite)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.page)
        }
    }
}
