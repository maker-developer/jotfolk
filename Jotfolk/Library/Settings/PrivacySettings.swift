import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Account › Privacy and the Web: everything of the person's that anyone with a link can reach, in
/// one list, each with a way to close it; and the links other AI apps read through.
struct PrivacySettings: View {
    @Environment(\.openURL) private var openURL
    @Query private var pages: [Page]
    @Query private var views: [ViewDefinition]
    @State private var isAsking = true
    @State private var working: UUID?
    @State private var failure: String?
    #if os(iOS)
    @AppStorage(PhoneSearch.key, store: .standard) private var isInPhoneSearch = true
    #endif

    private var sync: AccountSync? { AccountSpaces.shared.current?.sync }

    /// Something open: its name here, or none when it's in the trash for good or not on this device.
    private struct Open: Identifiable {
        let id: UUID
        let title: String
    }

    /// From what the server says is open, not from the pages here: one in the trash is still out there.
    private var published: [Open] {
        (sync?.published.slugs.keys).map { ids in
            ids.map { id in Open(id: id, title: pages.first { $0.uuid == id }?.displayTitle ?? String(localized: "A page that isn't here")) }
                .sorted { ($0.title, $0.id.uuidString) < ($1.title, $1.id.uuidString) }
        } ?? []
    }

    private var openForms: [Open] {
        (sync?.forms.links.values.filter(\.isOpen)).map { links in
            links.map { link in Open(id: link.view, title: views.first { $0.uuid == link.view }?.database?.hostPage?.displayTitle ?? String(localized: "A form that isn't here")) }
                .sorted { ($0.title, $0.id.uuidString) < ($1.title, $1.id.uuidString) }
        } ?? []
    }

    /// Nothing is said to be closed until the server has said so.
    private var isKnown: Bool {
        guard let sync, CloudAccount.shared.isSignedIn else { return true }
        return sync.published.isLoaded && sync.forms.isLoaded
    }

    var body: some View {
        SettingsPage("Privacy and the Web") {
            if published.isEmpty && openForms.isEmpty, !isKnown {
                Text(isAsking ? "Looking at what's open…" : "Couldn't check what's open. Look at your connection and come back.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            } else if published.isEmpty && openForms.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text("Nothing of yours is on the web")
                        .font(.jfHeading3)
                        .foregroundStyle(Theme.ink)
                    Text("Pages you publish and forms you open will show here, to close them.")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .transition(.opacity)
            } else {
                SettingsGroup("Anyone with the Link Can See") {
                    ForEach(published) { page in
                        item(page.title, Text("Published page"), id: page.id, link: sync?.published.link(of: page.id)) {
                            Button(role: .destructive) { stopPublishing(page.id) } label: { Label("Stop Publishing", glyph: .close) }
                        }
                    }
                    ForEach(openForms) { form in
                        item(form.title, Text("Open form"), id: form.id, link: sync?.forms.link(of: form.id)) {
                            Button(role: .destructive) { closeForm(form.id) } label: { Label("Stop Taking Answers", glyph: .close) }
                        }
                    }
                }
                .transition(.opacity)
            }

            #if os(iOS)
            SettingsGroup {
                SettingsToggle(Text("Pages in the \(UIDevice.current.model)'s search"), subtitle: Text("Found without opening Jotfolk. They don't leave this device."), isOn: $isInPhoneSearch)
            }
            .onChange(of: isInPhoneSearch) { PhoneSearch.shared.refresh() }
            #endif

            SettingsGroup {
                NavigationLink { ConnectAIScreen() } label: {
                    SettingsRow(Text("Connect AI"), subtitle: Text("So Claude, ChatGPT and others read your pages."), opens: true)
                }
                .buttonStyle(.pressableRow)
            }
        }
        .animation(Theme.Motion.standard, value: published.count + openForms.count)
        .animation(Theme.Motion.standard, value: isKnown)
        .alert("Couldn’t Change It", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: failure ?? "")
        }
        .task {
            await sync?.published.refresh(force: true)
            await sync?.forms.refresh(force: true)
            isAsking = false
        }
    }

    /// Something open to the web: what it is, and its link and the way to close it at the end.
    private func item(_ title: String, _ kind: Text, id: UUID, link: URL?, @ViewBuilder close: () -> some View) -> some View {
        SettingsRow(Text(verbatim: title), subtitle: kind) {
            Menu {
                if let link {
                    Button { openURL(link) } label: { Label("Open Link", glyph: .externalLink) }
                    ShareLink(item: link) { Label("Share Link", glyph: .upload) }
                }
                close()
            } label: {
                busyOrMore(id)
            }
            .accessibilityLabel(Text("More"))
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
