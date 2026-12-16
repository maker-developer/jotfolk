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
        SettingsPage("Your Data", summary: "Your pages live in your account and on your devices.", ink: .honey, glyph: .folder) {
            SettingsGroup("In Your Account") {
                SettingsRow(Text("Pages"), detail: "\(pages.filter { $0.kind == .document }.count)")
                SettingsRow(Text("Databases"), detail: "\(pages.filter { $0.kind == .database }.count)")
                SettingsRow(Text("Database Rows"), detail: "\(pages.filter { $0.kind == .row }.count)")
            }

            SettingsGroup("Bring In", footer: Text("Pages, databases and files from an export in Markdown & CSV.")) {
                Button { showsImport = true } label: {
                    SettingsRow(Text("Import Pages"), opens: true)
                }
                .buttonStyle(.pressableRow)
            }

            SettingsGroup("Trash", footer: (autoEmptyTrash ? Text("Pages go for good \(Preferences.trashDays) days after they’re moved to the Trash.") : Text("Pages stay in the Trash until you empty it."))) {
                SettingsToggle(Text("Empty On Its Own"), isOn: $autoEmptyTrash)
                if !trashedRoots.isEmpty {
                    SettingsAction(Text("Empty Trash Now"),
                                   subtitle: Text("^[\(trashedRoots.count) page](inflect: true) in the Trash"),
                                   isDestructive: true) { confirmsEmpty = true }
                }
            }
        }
        .sheet(isPresented: $showsImport) { ImportPagesSheet() }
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
