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
                        InkMark(.mist, glyph: .trash, size: Theme.Icon.empty, splashes: false)
                    }
                } description: {
                    Text("Pages in the trash are deleted after 30 days.")
                }
                .foregroundStyle(Theme.graphite)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Quiet rows on the white page, like Pages.
                List {
                    Section {
                        ForEach(trashedRoots) { page in
                            row(for: page)
                                .listRowBackground(Color.clear)
                                .listRowInsets(ProjectsRowMetrics.insets)
                                .alignmentGuide(.listRowSeparatorLeading) { _ in ProjectsRowMetrics.textInset(depth: 0) }
                        }
                    } footer: {
                        Text("Pages in the trash are deleted after 30 days.")
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                            .padding(.top, Theme.Space.s)
                    }
                    .listSectionSeparator(.hidden)
                }
                .listStyle(.plain)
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
            PageBadge(page: page, size: ProjectsRowMetrics.badge(depth: 0), radius: ProjectsRowMetrics.radius(depth: 0))
                .opacity(0.7)
            VStack(alignment: .leading, spacing: 1) {
                Text(page.displayTitle)
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Group {
                    // Where it was, so it is clear what restoring brings back.
                    if let trashedAt = page.trashedAt {
                        if let path = page.pathDescription, !path.isEmpty {
                            Text(verbatim: "\(path) · ") + Text("Deleted \(trashedAt, format: .relative(presentation: .named))")
                        } else {
                            Text("Deleted \(trashedAt, format: .relative(presentation: .named))")
                        }
                    }
                }
                .font(.footnote)
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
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
        .frame(minHeight: 38)
    }
}
