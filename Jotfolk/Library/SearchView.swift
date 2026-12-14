import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// The iPhone search tab: titles and text of every page, newest first.
struct SearchView: View {
    @Environment(AppModel.self) private var appModel

    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }, sort: \Page.updatedAt, order: .reverse)
    private var pages: [Page]

    @State private var query = ""

    private var documents: [Page] {
        pages.filter { $0.kind != .row }
    }

    private var results: [Page] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return Array(documents.prefix(8)) }
        return documents.filter {
            $0.title.localizedStandardContains(query) || $0.plainTextCache.localizedStandardContains(query)
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(results) { page in
                    Button {
                        appModel.open(page)
                    } label: {
                        PageRowLabel(page: page, showsPath: true)
                    }
                    .foregroundStyle(Theme.ink)
                    .listRowBackground(Color.clear)
                }
            } header: {
                Text(query.isEmpty ? "Recent" : "Results")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.page)
        .overlay {
            if !query.isEmpty && results.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("No Results")
                    } icon: {
                        InkGlyph(.searchSoft, size: 32, trigger: query.count)
                    }
                } description: {
                    Text("Nothing matches “\(query)”.")
                }
                .foregroundStyle(Theme.graphite)
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: Text("Search pages"))
    }
}
