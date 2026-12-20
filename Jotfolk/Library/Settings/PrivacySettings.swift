import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Account › Privacy and the Web: everything of the person's that anyone outside their account
/// can reach, in one place, each with a way to turn it off: the links AI apps read through,
/// pages published on the web and forms open to answers.
struct PrivacySettings: View {
    @Environment(\.openURL) private var openURL
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }) private var pages: [Page]
    @Query private var views: [ViewDefinition]
    @State private var showsConnectAI = false
    @State private var working: UUID?
    @State private var failure: String?

    private var sync: AccountSync? { AccountSpaces.shared.current?.sync }

    private var published: [Page] {
        guard let slugs = sync?.published.slugs else { return [] }
        return pages.filter { slugs[$0.uuid] != nil }.sorted { $0.displayTitle < $1.displayTitle }
    }

    private var openForms: [ViewDefinition] {
        guard let links = sync?.forms.links else { return [] }
        return views.filter { links[$0.uuid]?.isOpen == true }
    }

    var body: some View {
        SettingsPage("Privacy and the Web", summary: "What can be seen from outside your account, and how to close it.", ink: .mist, glyph: .lock) {
            SettingsGroup("AI Apps", footer: Text("Private links that let Claude, ChatGPT and other apps read your pages.")) {
                Button { showsConnectAI = true } label: {
                    SettingsRow(Text("Connect AI"), opens: true)
                }
                .buttonStyle(.pressableRow)
            }

            SettingsGroup("On the Web", footer: (published.isEmpty ? Text("Pages you publish from their ⋯ menu show here.") : Text("Anyone with the link can read these pages."))) {
                if published.isEmpty {
                    SettingsRow(Text("No published pages")) { EmptyView() }
                        .foregroundStyle(Theme.graphite)
                }
                ForEach(published) { page in
                    SettingsRow(Text(page.displayTitle)) {
                        Menu {
                            if let link = sync?.published.link(of: page.uuid) {
                                Button { openURL(link) } label: { Label("Open Link", glyph: .externalLink) }
                                ShareLink(item: link) { Label("Share Link", glyph: .upload) }
                            }
                            Button(role: .destructive) { stopPublishing(page.uuid) } label: {
                                Label("Stop Publishing", glyph: .close)
                            }
                        } label: {
                            busyOrMore(page.uuid)
                        }
                    }
                }
            }

            SettingsGroup("Public Forms", footer: (openForms.isEmpty ? Text("Forms you open to answers from the web show here.") : Text("Anyone with the link can send answers to these forms."))) {
                if openForms.isEmpty {
                    SettingsRow(Text("No open forms")) { EmptyView() }
                        .foregroundStyle(Theme.graphite)
                }
                ForEach(openForms) { view in
                    SettingsRow(Text(view.database?.hostPage?.displayTitle ?? String(localized: "Untitled")),
                                subtitle: Text(view.name.isEmpty ? String(localized: "Form") : view.name)) {
                        Menu {
                            if let link = sync?.forms.link(of: view.uuid) {
                                Button { openURL(link) } label: { Label("Open Link", glyph: .externalLink) }
                                ShareLink(item: link) { Label("Share Link", glyph: .upload) }
                            }
                            Button(role: .destructive) { closeForm(view.uuid) } label: {
                                Label("Stop Taking Answers", glyph: .close)
                            }
                        } label: {
                            busyOrMore(view.uuid)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showsConnectAI) { ConnectAISheet() }
        .alert("Couldn’t Change It", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: failure ?? "")
        }
        .task {
            await sync?.published.refresh(force: true)
            await sync?.forms.refresh(force: true)
        }
    }

    @ViewBuilder
    private func busyOrMore(_ id: UUID) -> some View {
        if working == id {
            ProgressView().controlSize(.small)
        } else {
            GlyphIcon(.moreHorizontal, size: Theme.Icon.m)
                .foregroundStyle(Theme.graphite)
                .frame(width: Theme.Control.touch, height: Theme.Control.touch)
                .contentShape(.rect)
        }
    }

    private func stopPublishing(_ page: UUID) {
        working = page
        Task {
            do { try await sync?.published.unpublish(page) } catch { failure = error.localizedDescription }
            working = nil
        }
    }

    private func closeForm(_ view: UUID) {
        working = view
        Task {
            do { try await sync?.forms.close(view) } catch { failure = error.localizedDescription }
            working = nil
        }
    }
}
