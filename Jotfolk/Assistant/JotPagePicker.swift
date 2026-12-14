import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// Picks the page Jot reads with the next messages: newest first, with a search.
struct JotPagePicker: View {
    /// The page Jot reads now, marked with a check.
    let current: UUID?
    let pick: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }, sort: \Page.updatedAt, order: .reverse)
    private var pages: [Page]
    @State private var query = ""

    private var results: [Page] {
        let query = query.trimmingCharacters(in: .whitespaces)
        return pages
            .filter { $0.kind != .row }
            .filter { query.isEmpty || $0.title.localizedStandardContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(results.enumerated()), id: \.element.id) { index, page in
                    Button {
                        pick(page.uuid)
                        dismiss()
                    } label: {
                        HStack(spacing: Theme.Space.s) {
                            PageRowLabel(page: page, showsPath: true)
                            Spacer(minLength: Theme.Space.s)
                            if page.uuid == current {
                                GlyphIcon(.check, size: Theme.Icon.m, weight: 1.8)
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressableRow)
                    .foregroundStyle(Theme.ink)
                    .listRowBackground(Color.clear)
                    .jfArrival(index)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .searchable(text: $query, prompt: Text("Search pages"))
            .navigationTitle(Text("Choose a Page"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Label("Cancel", glyph: .chevronDown, weight: GlyphStroke.bar)
                    }
                }
            }
        }
        // The sheet's own Liquid Glass shows through: no paper behind it.
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }
}
