import SwiftUI
import SwiftData
import UserNotifications
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The person's profile and everything that belongs to them: their name at the top, to edit in
/// place, and who they signed in as; how sync is going; Jot, sounds and notifications; what is
/// in the library; and, at the foot, signing out and, quieter, deleting the account.
/// The rows are quiet groups on paper (`AccountParts.swift`), like Home and Jot's list.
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
    @State private var showsConnectAI = false
    @State private var isRestoring = false
    @State private var notificationsAllowed: Bool?
    /// The name as last sent to the account.
    @State private var sentName: String?

    private var owned: [MarketplaceItem] { store.items.filter(store.owns) }
    private var cloud: CloudAccount { CloudAccount.shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    AccountHeader(
                        name: $name,
                        email: cloud.email ?? cloud.session?.displayName ?? "",
                        provider: cloud.isSignedIn ? cloud.providerName : ""
                    )
                    .jfArrival(0)

                    if let sync = AccountSpaces.shared.current?.sync {
                        AccountGroup {
                            SyncStatusRow(sync: sync)
                        }
                        .jfArrival(1)
                    }

                    AccountGroup("App") {
                        Button { showsJotSettings = true } label: {
                            AccountRow(title: Text(verbatim: "Jot"), subtitle: Text("Conversations and usage"), opens: true) {
                                AccountBadge(.peach) { JotCat.image(size: Theme.Icon.m) }
                            }
                        }
                        .buttonStyle(.pressableRow)

                        Button { showsConnectAI = true } label: {
                            AccountRow(title: Text("Connect AI"), subtitle: Text("Claude, ChatGPT and other apps"), opens: true) {
                                AccountBadge(.link, .sky)
                            }
                        }
                        .buttonStyle(.pressableRow)

                        AccountRow(title: Text("Sounds")) {
                            AccountBadge(.sparkle, .lavender)
                        } trailing: {
                            Toggle(isOn: $soundsOn) { Text("Sounds") }
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .tint(Theme.accent)
                        }

                        Button { openNotificationSettings() } label: {
                            AccountRow(
                                title: Text("Notifications"),
                                detail: notificationsAllowed.map { $0 ? String(localized: "On") : String(localized: "Off") },
                                opens: true
                            ) {
                                AccountBadge(.bellClassic, .rose)
                            }
                        }
                        .buttonStyle(.pressableRow)
                    }
                    .jfArrival(2)

                    AccountGroup("Library") {
                        AccountRow(title: Text("Pages"), detail: "\(pages.filter { $0.kind != .row }.count)") {
                            AccountBadge(.fileText, .sky)
                        }
                        AccountRow(title: Text("Databases"), detail: "\(pages.filter { $0.kind == .database }.count)") {
                            AccountBadge(.table, .sage)
                        }
                        Button { showsImport = true } label: {
                            AccountRow(title: Text("Import Pages"), opens: true) {
                                AccountBadge(.arrowDown, .sand)
                            }
                        }
                        .buttonStyle(.pressableRow)
                    }
                    .jfArrival(3)

                    if Features.marketplace {
                        AccountGroup("Templates") {
                            NavigationLink {
                                OwnedTemplatesList()
                            } label: {
                                AccountRow(title: Text("My Templates"), detail: "\(owned.count)", opens: true) {
                                    AccountBadge(.bag, .mint)
                                }
                            }
                            .buttonStyle(.pressableRow)
                            Button {
                                Task {
                                    isRestoring = true
                                    await store.restore()
                                    isRestoring = false
                                }
                            } label: {
                                AccountRow(title: Text("Restore Purchases")) {
                                    AccountBadge(.sync, .mint)
                                } trailing: {
                                    if isRestoring { ProgressView().controlSize(.small) }
                                }
                            }
                            .buttonStyle(.pressableRow)
                            Button {
                                dismiss()
                                appModel.tab = .marketplace
                                appModel.selection = .marketplace
                            } label: {
                                AccountRow(title: Text("Open Marketplace"), opens: true) {
                                    AccountBadge(.store, .mint)
                                }
                            }
                            .buttonStyle(.pressableRow)
                        }
                        .jfArrival(4)
                    }

                    VStack(spacing: Theme.Space.l) {
                        AccountGroup {
                            Button { isConfirmingSignOut = true } label: {
                                AccountRow(title: Text("Sign Out")) {
                                    AccountBadge(.logOut, .mist)
                                }
                            }
                            .buttonStyle(.pressableRow)
                        }

                        // Deleting is quiet text, away from everything else, so it isn't hit by a slip.
                        Button { showsDeleteAccount = true } label: {
                            Text("Delete Account")
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.overdue)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: Theme.Control.touch)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.pressable)

                        Text(verbatim: "Jotfolk \(Self.version)")
                            .font(.caption)
                            .foregroundStyle(Theme.graphite.opacity(0.85))
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.top, Theme.Space.s)
                    .jfArrival(5)
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxl)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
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
            .sheet(isPresented: $showsConnectAI) { ConnectAISheet() }
            #if DEBUG
            // Screenshots: `-aiDemo` opens Connect AI with sample links.
            .onAppear { if ConnectAISheet.isDemo { showsConnectAI = true } }
            #endif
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
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 600)
        #endif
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
            // "Synced 2 minutes ago" keeps up while the sheet is open.
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                AccountRow(title: Text("Sync"), subtitle: Text(detail)) {
                    AccountBadge(.sky) {
                        SyncMark(isWorking: sync.isWorking, done: syncedCount, size: Theme.Icon.s + 2)
                    }
                }
            }
        }
        .buttonStyle(.pressableRow)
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
