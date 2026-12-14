import SwiftUI
import SwiftData
import UserNotifications
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The person's profile and everything that belongs to them: name, sign-in, templates they
/// own, Jot, notifications and what is stored on this device.
///
/// The signed-in account, how its sync is going, and signing out or deleting it.
struct AccountView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @Environment(MarketplaceStore.self) private var store
    @AppStorage("account.name") private var name = ""
    // Sounds are the device's, not the account's.
    @AppStorage(Sounds.enabledKey, store: .standard) private var soundsOn = true
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }) private var pages: [Page]
    @State private var showsJotSettings = false
    @State private var isConfirmingSignOut = false
    @State private var showsDeleteAccount = false
    @State private var showsImport = false
    @State private var isRestoring = false
    @State private var notificationsAllowed: Bool?
    /// The name as last sent to the account.
    @State private var sentName: String?

    private var owned: [MarketplaceItem] { store.items.filter(store.owns) }
    private var cloud: CloudAccount { CloudAccount.shared }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        VStack(spacing: Theme.Space.m) {
                            AccountAvatar(name: name, size: 84)
                            TextField("Your Name", text: $name)
                                .jfText(.heading2)
                                .multilineTextAlignment(.center)
                                .textFieldStyle(.plain)
                                #if os(iOS)
                                .textContentType(.name)
                                #endif
                                .submitLabel(.done)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Theme.Space.m)
                        .listRowBackground(Color.clear)
                    }

                    Section {
                        HStack(spacing: Theme.Space.m) {
                            GlyphIcon(.user, size: Theme.Icon.m).foregroundStyle(Theme.graphite).frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: cloud.email ?? cloud.session?.displayName ?? "").foregroundStyle(Theme.ink).lineLimit(1)
                                Text("Signed in with \(cloud.providerName)").font(.jfLabel).foregroundStyle(Theme.graphite)
                            }
                        }
                        if let sync = AccountSpaces.shared.current?.sync {
                            SyncStatusRow(sync: sync)
                        }
                        Button(role: .destructive) { isConfirmingSignOut = true } label: {
                            Text("Sign Out")
                        }
                        Button(role: .destructive) { showsDeleteAccount = true } label: {
                            Text("Delete Account")
                        }
                    }

                    if Features.marketplace {
                    Section {
                        NavigationLink {
                            OwnedTemplatesList()
                        } label: {
                            row(.bag, "My Templates", detail: "\(owned.count)")
                        }
                        Button {
                            Task {
                                isRestoring = true
                                await store.restore()
                                isRestoring = false
                            }
                        } label: {
                            HStack {
                                row(.sync, "Restore Purchases", detail: nil)
                                if isRestoring { ProgressView() }
                            }
                        }
                        Button {
                            dismiss()
                            appModel.tab = .marketplace
                            appModel.selection = .marketplace
                        } label: {
                            row(.store, "Open Marketplace", detail: nil)
                        }
                    } header: {
                        SectionLabel("Templates")
                    }
                    }

                    Section {
                        Button { showsJotSettings = true } label: {
                            HStack(spacing: Theme.Space.m) {
                                JotCat.image(size: Theme.Icon.m).foregroundStyle(Theme.graphite).frame(width: 22)
                                Text(verbatim: "Jot").foregroundStyle(Theme.ink)
                                Spacer()
                            }
                        }
                        Toggle(isOn: $soundsOn) {
                            HStack(spacing: Theme.Space.m) {
                                GlyphIcon(.sparkle, size: Theme.Icon.m).foregroundStyle(Theme.graphite).frame(width: 22)
                                Text("Sounds").foregroundStyle(Theme.ink)
                            }
                        }
                        .tint(Theme.accent)
                        Button { openNotificationSettings() } label: {
                            row(.bellClassic, "Notifications", detail: notificationsAllowed.map { $0 ? String(localized: "On") : String(localized: "Off") })
                        }
                    } header: {
                        SectionLabel("App")
                    }

                    Section {
                        row(.fileText, "Pages", detail: "\(pages.filter { $0.kind != .row }.count)")
                        row(.layoutList, "Databases", detail: "\(pages.filter { $0.kind == .database }.count)")
                        Button { showsImport = true } label: {
                            row(.arrowDown, "Import Pages", detail: nil)
                        }
                    } header: {
                        SectionLabel("Library")
                    } footer: {
                        Text(verbatim: "Jotfolk \(Self.version)")
                            .frame(maxWidth: .infinity)
                            .padding(.top, Theme.Space.xl)
                    }
                }
                .listRowBackground(Theme.paper)
            }
            .jfGroupedBackground()
            .navigationTitle("Account")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Glyph.chevronDown.image(size: Theme.Icon.l, weight: GlyphStroke.bar) }
                        .accessibilityLabel(Text("Close"))
                }
            }
            .sheet(isPresented: $showsJotSettings) { JotDetailsSheet(showsConversation: false) }
            .sheet(isPresented: $showsImport) { ImportPagesSheet() }
            .sheet(isPresented: $showsDeleteAccount) { DeleteAccountSheet() }
            .confirmationDialog("Sign out of Jotfolk?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    dismiss()
                    cloud.signOut()
                }
            } message: {
                Text("Your pages stay in your account.")
            }
            .task(id: name) {
                // A second after the last letter typed, the name goes to the account.
                guard let sentName else {
                    self.sentName = name
                    return
                }
                guard name != sentName, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                self.sentName = name
                await cloud.setProfileName(name)
            }
            .task {
                let settings = await UNUserNotificationCenter.current().notificationSettings()
                notificationsAllowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            }
        }
    }

    private func row(_ glyph: Glyph, _ title: LocalizedStringKey, detail: String?) -> some View {
        HStack(spacing: Theme.Space.m) {
            GlyphIcon(glyph, size: Theme.Icon.m).foregroundStyle(Theme.graphite).frame(width: 22)
            Text(title).foregroundStyle(Theme.ink)
            Spacer()
            if let detail { Text(detail).foregroundStyle(Theme.graphite) }
        }
    }

    private func openNotificationSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
        #endif
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

/// How the account's sync is going. Tapping it syncs now.
private struct SyncStatusRow: View {
    let sync: AccountSync
    @State private var syncedCount = 0

    var body: some View {
        Button { sync.syncNow() } label: {
            HStack(spacing: Theme.Space.m) {
                SyncMark(isWorking: sync.isWorking, done: syncedCount)
                    .foregroundStyle(Theme.graphite)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sync").foregroundStyle(Theme.ink)
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        Text(detail).font(.jfLabel).foregroundStyle(Theme.graphite)
                    }
                }
                Spacer()
            }
        }
        // Each sync that ends well draws the check again.
        .onChange(of: sync.isWorking) { _, working in
            if !working, sync.status == .idle { syncedCount += 1 }
        }
    }

    private var detail: String {
        switch sync.status {
        case .idle:
            if let last = sync.lastSynced {
                String(localized: "Synced \(last.formatted(.relative(presentation: .named)))")
            } else {
                String(localized: "Getting ready to sync…")
            }
        case .syncing: String(localized: "Syncing…")
        case .offline: String(localized: "Offline")
        case .failed(let message): String(localized: "Couldn't sync: \(message)")
        }
    }
}

/// The person's initials in a soft circle, or the cat when there is no name yet.
struct AccountAvatar: View {
    let name: String
    var size: CGFloat = 32

    private var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    var body: some View {
        ZStack {
            Circle().fill(Theme.accent.opacity(0.16))
            if initials.isEmpty {
                GlyphIcon(.user, size: size * 0.48).foregroundStyle(Theme.accent)
            } else {
                Text(initials)
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.accent)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Templates the person owns, to start a page from any of them.
private struct OwnedTemplatesList: View {
    @Environment(MarketplaceStore.self) private var store
    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let owned = store.items.filter(store.owns)
        List {
            if owned.isEmpty {
                Text("Templates you get in the marketplace appear here.")
                    .foregroundStyle(Theme.graphite)
            }
            ForEach(owned) { item in
                Button {
                    let repository = PageRepository(context: modelContext)
                    let page = repository.createPage()
                    repository.apply(item.pageTemplate(), to: page)
                    appModel.open(page)
                } label: {
                    HStack(spacing: Theme.Space.m) {
                        TemplateCover(item: item, showsTitle: false, badge: false)
                            .frame(width: 64, height: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name.value()).foregroundStyle(Theme.ink)
                            Text("Use Template").font(.jfSecondary).foregroundStyle(Theme.accent)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.page)
        .navigationTitle("My Templates")
    }
}
