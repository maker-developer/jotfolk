import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Pages in the trash: a touch brings one back; swiped or held, it can go for good.
struct TrashView: View {
    @AppStorage(Preferences.Key.autoEmptyTrash) private var autoEmptyTrash = true
    @Environment(\.modelContext) private var modelContext

    @Query(filter: #Predicate<Page> { $0.trashedAt != nil })
    private var trashed: [Page]

    @State private var isConfirmingEmpty = false
    /// The trash was just emptied here: the picture comes in with a puff of watercolor.
    @State private var justEmptied = false
    /// The one about to go for good.
    @State private var going: Page?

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
                InkVignette(
                    scene: .emptyTrash, width: 250, accent: .fallingLeaf,
                    title: Text("The trash is empty"),
                    detail: autoEmptyTrash ? Text("What you delete waits here \(Preferences.trashDays) days.") : Text("What you delete waits here until you empty it."),
                    puff: justEmptied
                )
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
                        (autoEmptyTrash ? Text("Each goes for good after \(Preferences.trashDays) days.") : Text("They stay until you empty the trash."))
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
        .fadesUnderBar()
        .navigationTitle("Trash")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if !trashedRoots.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("Empty Trash") { isConfirmingEmpty = true }
                }
            }
        }
        .confirmationDialog("Empty the trash?", isPresented: $isConfirmingEmpty, titleVisibility: .visible) {
            Button("Empty Trash", role: .destructive) {
                Sounds.delete()
                justEmptied = true
                withAnimation { repository.emptyTrash() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All pages in the trash will be deleted permanently.")
        }
        .confirmationDialog(Text("Delete “\(going?.displayTitle ?? "")” for good?"), isPresented: Binding(get: { going != nil }, set: { if !$0 { going = nil } }), titleVisibility: .visible) {
            Button("Delete Permanently", role: .destructive) {
                guard let going else { return }
                Sounds.delete()
                withAnimation(Theme.Motion.standard) { repository.deletePermanently(going) }
            }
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
                            Text(verbatim: "\(path) · " + String(localized: "Deleted \(trashedAt, format: .relative(presentation: .named))"))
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
            Button { restore(page) } label: {
                Text("Restore")
                    .font(.jfSecondary.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: Theme.Control.touch)
                    .contentShape(.rect)
            }
            .buttonStyle(.pressable)
        }
        .contentShape(.rect)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { going = page } label: { Label("Delete Permanently", glyph: .trash) }
        }
        .contextMenu {
            Button { restore(page) } label: { Label("Restore", glyph: .undo) }
            Button(role: .destructive) { going = page } label: { Label("Delete Permanently", glyph: .trash) }
        }
        .frame(minHeight: 38)
    }

    private func restore(_ page: Page) {
        withAnimation(Theme.Motion.standard) { repository.restore(page) }
    }
}
