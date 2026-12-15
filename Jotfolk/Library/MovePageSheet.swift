import SwiftUI
import SwiftData
import JotfolkData
import JotfolkDesign

/// Picks a new parent for a page (or the top level).
struct MovePageSheet: View {
    let page: Page
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    private var repository: PageRepository { PageRepository(context: modelContext) }

    /// Every page that is not this page, one of its subpages, or its current parent.
    private var destinations: [Page] {
        repository.livePages()
            .filter { !page.contains($0) && $0.uuid != page.parent?.uuid }
            .sorted { ($0.pathDescription ?? "", $0.displayTitle) < ($1.pathDescription ?? "", $1.displayTitle) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section { InkSheetHeader(ink: .sky, glyph: .arrowRight, title: page.displayTitle) }
                Group {
                    if page.parent != nil {
                        Button {
                            move(to: nil)
                        } label: {
                            Label("Top level", glyph: .layout)
                        }
                    }
                    ForEach(destinations) { destination in
                        Button {
                            move(to: destination)
                        } label: {
                            PageRowLabel(page: destination, showsPath: true)
                        }
                    }
                }
                .listRowBackground(Theme.paper)
            }
            .jfGroupedBackground()
            .foregroundStyle(Theme.ink)
            .navigationTitle("Move To")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 440)
        #endif
    }

    private func move(to destination: Page?) {
        try? repository.move(page, to: destination)
        dismiss()
    }
}
