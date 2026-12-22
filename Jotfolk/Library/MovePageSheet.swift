import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// Where to put one page or several: the folders first, each under the one it's in, then the
/// rest of the pages, found by name; and a new folder made on the spot.
struct MovePageSheet: View {
    let pages: [Page]
    /// Moves them; without it they're moved here, plainly.
    var move: (([Page], Page?) -> Void)?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var draft: FolderDraft?

    private var repository: PageRepository { PageRepository(context: modelContext) }

    private struct Place: Identifiable {
        let page: Page
        let depth: Int
        var id: UUID { page.uuid }
    }

    /// Every page that isn't one of these or inside one.
    private var live: [Page] { repository.livePages().filter { place in !pages.contains { $0.contains(place) } } }

    private func folders(_ live: [Page]) -> [Place] {
        var result: [Place] = []
        func add(_ page: Page, _ depth: Int) {
            guard page.kind != .row, !pages.contains(where: { $0.contains(page) }) else { return }
            if page.isFolder { result.append(Place(page: page, depth: depth)) }
            // A code project's folders are its own business.
            guard !page.isCodeProject else { return }
            for child in page.visibleChildren { add(child, page.isFolder ? depth + 1 : depth) }
        }
        for root in live.filter({ $0.parent == nil }).sorted(by: Page.siblingOrder) { add(root, 0) }
        return result
    }

    var body: some View {
        let live = live
        let folders = folders(live)
        NavigationStack {
            List {
                Group {
                if query.isEmpty {
                    Section {
                        Button { draft = FolderDraft() } label: {
                            row(Text("New Folder…")) { GlyphIcon(.plus, size: 22, weight: GlyphStroke.control).frame(width: 34) }
                        }
                        if pages.contains(where: { $0.parent != nil }) {
                            Button { move(to: nil) } label: {
                                row(Text("Outside Any Folder")) { GlyphIcon(.notebook, size: 22, weight: GlyphStroke.control).frame(width: 34) }
                            }
                        }
                    }
                    Section {
                        ForEach(folders) { place in
                            Button { move(to: place.page) } label: {
                                row(Text(place.page.displayTitle)) { PageGlyph(page: place.page, size: 34) }
                                    .padding(.leading, CGFloat(place.depth) * 22)
                            }
                            .disabled(isThere(place.page))
                        }
                    } header: {
                        if !folders.isEmpty { ProjectsSectionLabel("Folders") }
                    }
                }
                Section {
                    ForEach(live.filter { query.isEmpty ? !$0.isFolder && $0.kind == .document && $0.fileType == nil : $0.displayTitle.localizedStandardContains(query) }
                        .sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }, id: \.uuid) { page in
                        Button { move(to: page) } label: {
                            row(Text(page.displayTitle), path: page.pathDescription) { PageGlyph(page: page, size: 30).frame(width: 34) }
                        }
                        .disabled(isThere(page))
                    }
                } header: {
                    if query.isEmpty { ProjectsSectionLabel("Inside a Page") }
                }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.page)
            .searchable(text: $query, prompt: Text("Search pages"))
            .navigationTitle(pages.count == 1 ? Text("Move To") : Text("Move \(pages.count) Pages"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sheet(item: $draft) { draft in
                FolderSheet(draft: draft) { folder in move(to: folder) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 440)
        #endif
    }

    private func isThere(_ place: Page) -> Bool { pages.allSatisfy { $0.parent?.uuid == place.uuid } }

    private func row<Icon: View>(_ title: Text, path: String? = nil, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: Theme.Space.m) {
            icon()
            VStack(alignment: .leading, spacing: 1) {
                title.font(.jfBody).foregroundStyle(Theme.ink).lineLimit(1)
                if let path { Text(verbatim: path).font(.footnote).foregroundStyle(Theme.graphite).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private func move(to destination: Page?) {
        if let move { move(pages, destination) } else {
            withAnimation(Theme.Motion.standard) { _ = try? repository.place(pages.filter { page in !(destination.map(page.contains) ?? false) }, in: destination) }
        }
        dismiss()
    }
}
