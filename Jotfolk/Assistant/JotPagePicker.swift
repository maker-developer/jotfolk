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
                        // Pages as in the Pages tab; the one Jot reads now has its check on a
                        // dab of Jot's peach.
                        PagesRow(page: page, line: .path) {
                            if page.uuid == current {
                                GlyphIcon(.check, size: Theme.Icon.s, weight: 1.8)
                                    .foregroundStyle(Theme.ink)
                                    .frame(width: 24, height: 24)
                                    .background {
                                        ZStack {
                                            InkBlob(variant: 1).fill(InkPaint.peach.fill.opacity(0.92))
                                            InkBlob(variant: 1).stroke(InkPaint.peach.rim.opacity(0.55), lineWidth: 0.8)
                                        }
                                    }
                                    .accessibilityLabel(Text("Selected"))
                            }
                        }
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
