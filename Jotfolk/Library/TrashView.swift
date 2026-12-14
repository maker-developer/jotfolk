import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// Pages in the trash: restore them or delete them for good.
struct TrashView: View {
    @Environment(\.modelContext) private var modelContext

    @Query(filter: #Predicate<Page> { $0.trashedAt != nil })
    private var trashed: [Page]

    @State private var isConfirmingEmpty = false

    private var repository: PageRepository { PageRepository(context: modelContext) }

    /// Only pages trashed directly; their subpages went with them.
    private var trashedRoots: [Page] {
        trashed
            .filter { $0.parent == nil || $0.parent?.trashedAt == nil }
            .sorted { ($0.trashedAt ?? .distantPast) > ($1.trashedAt ?? .distantPast) }
    }

    var body: some View {
        Group {
            if trashedRoots.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("The trash is empty")
                    } icon: {
                        InkGlyph(.trash, size: Theme.Icon.empty)
                    }
                } description: {
                    Text("Pages in the trash are deleted after 30 days.")
                }
                .foregroundStyle(Theme.graphite)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Group {
                        Section {
                            ForEach(trashedRoots) { page in
                                row(for: page)
                            }
                        } footer: {
                            Text("Pages in the trash are deleted after 30 days.")
                        }
                    }
                    .listRowBackground(Theme.paper)
                }
                .jfGroupedBackground()
                .pullToSync()
                .scrollContentBackground(.hidden)
            }
        }
        .background(Theme.page)
        .navigationTitle("Trash")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(role: .destructive) {
                    isConfirmingEmpty = true
                } label: {
                    Text("Empty Trash")
                }
                .disabled(trashedRoots.isEmpty)
            }
        }
        .confirmationDialog("Empty the trash?", isPresented: $isConfirmingEmpty, titleVisibility: .visible) {
            Button("Empty Trash", role: .destructive) {
                Sounds.delete()
                withAnimation { repository.emptyTrash() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All pages in the trash will be deleted permanently.")
        }
    }

    private func row(for page: Page) -> some View {
        HStack(spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                PageRowLabel(page: page, showsPath: true)
                if let trashedAt = page.trashedAt {
                    // Lines up under the page's title, past its icon.
                    Text("Deleted \(trashedAt, format: .relative(presentation: .named))")
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .padding(.leading, Theme.Icon.m + Theme.Space.m)
                }
            }
            Spacer()
            Button("Restore") {
                withAnimation { repository.restore(page) }
            }
            .buttonStyle(.bordered)
            Menu {
                Button("Delete Permanently", role: .destructive) {
                    Sounds.delete()
                    withAnimation { repository.deletePermanently(page) }
                }
            } label: {
                GlyphIcon(.moreHorizontal, size: Theme.Icon.l)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .fixedSize()
            .accessibilityLabel(Text("More"))
        }
        .padding(.vertical, Theme.Space.xs)
    }
}
