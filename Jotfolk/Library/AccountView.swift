import SwiftUI
import SwiftData
import UserNotifications
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// The person's profile and everything that belongs to them: name, sign-in, templates they
/// own, Jot, notifications and what is stored on this device.
///
/// Signing in is optional and quiet: the app works fully without it. It gives Jot a larger
/// daily allowance today and will carry sync later.
struct AccountView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @Environment(MarketplaceStore.self) private var store
    @AppStorage("account.name") private var name = ""
    @AppStorage(Sounds.enabledKey) private var soundsOn = true
    @Query(filter: #Predicate<Page> { $0.trashedAt == nil }) private var pages: [Page]
    @State private var showsJotSettings = false
    @State private var showsSignIn = false
    @State private var isConfirmingSignOut = false
    @State private var showsImport = false
    @State private var isRestoring = false
    @State private var notificationsAllowed: Bool?

    private var owned: [MarketplaceItem] { store.items.filter(store.owns) }
    private var cloud: CloudAccount { CloudAccount.shared }

    var body: some View {
        NavigationStack {
            List {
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
                        Text("Saved on this device")
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Space.m)
                    .listRowBackground(Color.clear)
                }

                Section {
                    if let email = cloud.email, cloud.isSignedIn {
                        HStack(spacing: Theme.Space.m) {
                            GlyphIcon(.user, size: Theme.Icon.m).foregroundStyle(Theme.graphite).frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: email).foregroundStyle(Theme.ink).lineLimit(1)
                                Text("Signed in").font(.jfLabel).foregroundStyle(Theme.graphite)
                            }
                        }
                        Button(role: .destructive) { isConfirmingSignOut = true } label: {
                            Text("Sign Out")
                        }
                    } else {
                        Button { showsSignIn = true } label: {
                            row(.user, "Sign In", detail: String(localized: "Optional"))
                        }
                    }
                } footer: {
                    if cloud.isSignedIn {
                        Text("Your pages stay on this device. Sync across iPhone, iPad and Mac is on its way.")
                    } else {
                        Text("Everything works without an account. Signing in gives Jot a larger daily allowance, and later keeps your pages in sync.")
                    }
                }

                Section("Templates") {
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
                }

                Section("App") {
                    Button { showsJotSettings = true } label: {
                        HStack(spacing: Theme.Space.m) {
                            JotCat.image().resizable().scaledToFit().frame(width: 20, height: 20).foregroundStyle(Theme.graphite)
                            Text(verbatim: "Jot").foregroundStyle(Theme.ink)
                            Spacer()
                            Text(appModel.assistant.hasKey ? String(localized: "Ready") : String(localized: "Set Up"))
                                .foregroundStyle(Theme.graphite)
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
                }

                Section("On This Device") {
                    row(.fileText, "Pages", detail: "\(pages.filter { $0.kind != .row }.count)")
                    row(.layoutList, "Databases", detail: "\(pages.filter { $0.kind == .database }.count)")
                    Button { showsImport = true } label: {
                        row(.arrowDown, "Import Pages", detail: nil)
                    }
                }

                Section {
                    row(.sparkle, "Version", detail: Self.version)
                } footer: {
                    Text("Made with care by Jotfolk Studio.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.page)
            .navigationTitle("Account")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Glyph.chevronDown.image(size: Theme.Icon.l) }
                        .accessibilityLabel(Text("Close"))
                }
            }
            .sheet(isPresented: $showsJotSettings) { AssistantKeySheet() }
            .sheet(isPresented: $showsImport) { ImportPagesSheet() }
            .sheet(isPresented: $showsSignIn) { SignInSheet() }
            .confirmationDialog("Sign out of Jotfolk?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    Task { await cloud.signOut() }
                }
            } message: {
                Text("Your pages stay on this device. Jot keeps working, with a guest's daily allowance.")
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
