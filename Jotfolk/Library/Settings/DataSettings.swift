import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Account › Your Data: what the account holds, bringing pages in, and the trash.
struct DataSettings: View {
    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }) private var pages: [Page]
    @Query(filter: #Predicate<Page> { $0.trashedAt != nil }) private var trashed: [Page]
    @AppStorage(Preferences.Key.autoEmptyTrash) private var autoEmptyTrash = true
    @State private var showsImport = false
    @State private var confirmsEmpty = false

    private var trashedRoots: [Page] { trashed.filter { $0.parent == nil || $0.parent?.trashedAt == nil } }

    var body: some View {
        let counts = Dictionary(grouping: pages, by: \.kind).mapValues(\.count)
        let written = counts[.document] ?? 0, databases = counts[.database] ?? 0, rows = counts[.row] ?? 0
        SettingsPage("Your Data") {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                ActivityNumber(value: written, label: written == 1 ? Text("page") : Text("pages"))
                ActivityNumber(value: databases, label: databases == 1 ? Text("database") : Text("databases"))
                ActivityNumber(value: rows, label: rows == 1 ? Text("row") : Text("rows"))
            }

            SettingsGroup {
                Button { showsImport = true } label: {
                    SettingsRow(Text("Import Pages"), subtitle: Text("From an export in Markdown & CSV."), opens: true)
                }
                .buttonStyle(.pressableRow)
            }

            SettingsGroup("Trash") {
                SettingsToggle(Text("Empty On Its Own"), subtitle: Text("\(Preferences.trashDays) days after a page is moved there."), isOn: $autoEmptyTrash)
                if !trashedRoots.isEmpty {
                    SettingsAction(Text("Empty Trash Now"),
                                   subtitle: Text("^[\(trashedRoots.count) page](inflect: true) in the Trash"),
                                   isDestructive: true) { confirmsEmpty = true }
                        .transition(.opacity)
                }
            }
        }
        .sheet(isPresented: $showsImport) { ImportPagesSheet().presentationBackground(Theme.page) }
        .confirmationDialog("Empty the Trash?", isPresented: $confirmsEmpty, titleVisibility: .visible) {
            Button("Empty Trash", role: .destructive) {
                Sounds.delete()
                withAnimation { PageRepository(context: modelContext).emptyTrash() }
            }
        } message: {
            Text("Pages in the Trash go for good, on all your devices.")
        }
    }
}
