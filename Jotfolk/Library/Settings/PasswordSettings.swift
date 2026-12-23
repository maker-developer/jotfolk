import SwiftUI
import JotfolkCore
import JotfolkDesign
#if os(iOS)
import UIKit

/// Account › Settings › Passwords: the ones Jot signs in with. They're kept on this device, behind
/// the person's face or code; here they're seen, added and taken off.
struct PasswordSettings: View {
    @State private var vault = Vault.shared
    @State private var browser = JotBrowser.shared
    @State private var isAdding = false
    @State private var forgets = false

    private var logins: [SavedLogin] { vault.logins.sorted { ($0.site, $0.username) < ($1.site, $1.username) } }

    var body: some View {
        SettingsPage("Passwords") {
            if logins.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text("Jot can sign in for you").font(.jfHeading3).foregroundStyle(Theme.ink)
                    Text("Keep a password here and Jot writes it on its site, after your face. It never sees it.")
                        .font(.jfSecondary).foregroundStyle(Theme.graphite).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                SettingsGroup(footer: Text("Only on this device. Jot uses them without seeing them.")) {
                    ForEach(logins) { login in
                        NavigationLink { PasswordDetail(id: login.id) } label: {
                            SettingsRow(Text(verbatim: login.site), subtitle: login.username.isEmpty ? nil : Text(verbatim: login.username), opens: true)
                        }
                        .buttonStyle(.pressableRow)
                    }
                }
            }
            SettingsGroup {
                SettingsAction(Text("Add a Password")) { isAdding = true }
            }
            if !browser.trusted.isEmpty {
                SettingsGroup("Jot Uses Without Asking", footer: Text("Buying, sending or deleting there is still asked every time.")) {
                    ForEach(browser.trusted, id: \.self) { site in
                        SettingsRow(Text(verbatim: site)) {
                            Button { withAnimation(Theme.Motion.standard) { browser.trusted.removeAll { $0 == site } } } label: {
                                GlyphIcon(.close, size: Theme.Icon.m).foregroundStyle(Theme.graphite).frame(width: Theme.Control.touch, height: Theme.Control.touch).contentShape(.rect)
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel(Text("Remove \(site)"))
                        }
                    }
                }
            }
            SettingsGroup {
                SettingsAction(Text("Sign Out of Every Site"), subtitle: Text("Clears what sites left in the browser. Your passwords stay."), isDestructive: true) { forgets = true }
            }
        }
        .onAppear { vault.catchUp() }
        .animation(Theme.Motion.standard, value: logins)
        .sheet(isPresented: $isAdding) { NewPasswordSheet() }
        .confirmationDialog("Sign out of every site?", isPresented: $forgets, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await browser.forgetSites() } }
        }
    }
}

/// One password: who, where, and what it is, once it's them.
private struct PasswordDetail: View {
    let id: UUID
    @State private var vault = Vault.shared
    @State private var password: String?
    @State private var copied = false
    @State private var failure: String?
    @State private var removes = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private var login: SavedLogin? { vault.logins.first { $0.id == id } }

    var body: some View {
        SettingsPage(LocalizedStringKey(stringLiteral: login?.site ?? "")) {
            if let login {
                SettingsGroup {
                    SettingsRow(Text("User"), detail: login.username.isEmpty ? "—" : login.username)
                    SettingsRow(Text("Password")) {
                        HStack(spacing: Theme.Space.xs) {
                            Text(verbatim: password ?? "••••••••")
                                .font(password == nil ? .jfBody : .system(.body, design: .monospaced))
                                .foregroundStyle(password == nil ? Theme.graphite : Theme.ink)
                                .lineLimit(2)
                                .contentTransition(.opacity)
                                .privacySensitive()
                            Button { toggle(login) } label: {
                                Image(systemName: password == nil ? "eye" : "eye.slash").font(.system(size: 17)).foregroundStyle(Theme.graphite)
                                    .frame(width: Theme.Control.touch, height: Theme.Control.touch).contentShape(.rect)
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel(password == nil ? Text("Show") : Text("Hide"))
                        }
                    }
                    SettingsAction(Text(copied ? "Copied" : "Copy Password"), subtitle: copied ? Text("It leaves the clipboard in a minute.") : nil) { copy(login) }
                }
                SettingsGroup("Where It's Used", footer: Text("Only on these exact sites: never on one that looks like them.")) {
                    ForEach(login.sites, id: \.self) { SettingsRow(Text(verbatim: $0)) { EmptyView() } }
                }
                if let failure {
                    Text(verbatim: failure).font(.jfSecondary).foregroundStyle(Theme.overdue)
                }
                SettingsGroup {
                    SettingsAction(Text("Delete Password"), isDestructive: true) { removes = true }
                }
            }
        }
        // Out of sight, it's hidden again.
        .onChange(of: scenePhase) { if scenePhase != .active { password = nil } }
        .onDisappear { password = nil }
        .task(id: password) {
            guard password != nil, (try? await Task.sleep(for: .seconds(30))) != nil else { return }
            withAnimation(Theme.Motion.quick) { password = nil }
        }
        .animation(Theme.Motion.quick, value: copied)
        .confirmationDialog("Delete this password?", isPresented: $removes, titleVisibility: .visible) {
            Button("Delete Password", role: .destructive) {
                if let login { vault.remove(login) }
                dismiss()
            }
        } message: { Text("It can't be undone. Your account on the site stays as it is.") }
    }

    private func toggle(_ login: SavedLogin) {
        guard password == nil else {
            withAnimation(Theme.Motion.quick) { password = nil }
            return
        }
        open(login, because: String(localized: "See your password for \(login.site)")) { secret in withAnimation(Theme.Motion.quick) { password = secret } }
    }

    private func copy(_ login: SavedLogin) {
        open(login, because: String(localized: "Copy your password for \(login.site)")) { secret in
            // Not to the person's other devices, and gone in a minute.
            UIPasteboard.general.setItems([["public.utf8-plain-text": secret]], options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(60)])
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(4))
                copied = false
            }
        }
    }

    private func open(_ login: SavedLogin, because reason: String, then use: @escaping (String) -> Void) {
        failure = nil
        Task {
            do { use(try await vault.open(login, because: reason)) } catch Vault.Failure.refused {} catch { failure = error.localizedDescription }
        }
    }
}

/// A password written in by hand.
private struct NewPasswordSheet: View {
    @State private var site = ""
    @State private var username = ""
    @State private var password = ""
    @State private var failure: String?
    @FocusState private var focus: Field?
    @Environment(\.dismiss) private var dismiss

    private enum Field { case site, user, password }
    private var isReady: Bool { !SavedLogin.clean(site).isEmpty && !password.isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    field { TextField("Site, like github.com", text: $site).keyboardType(.URL).focused($focus, equals: .site).submitLabel(.next).onSubmit { focus = .user } }
                    field { TextField("User or email", text: $username).textContentType(.username).keyboardType(.emailAddress).focused($focus, equals: .user).submitLabel(.next).onSubmit { focus = .password } }
                    field { SecureField("Password", text: $password).textContentType(.password).focused($focus, equals: .password).submitLabel(.done).onSubmit(save) }
                    if let failure { Text(verbatim: failure).font(.jfSecondary).foregroundStyle(Theme.overdue) }
                    Text("It's kept on this device, behind your face or your code. It isn't sent to Jotfolk nor to any AI.")
                        .font(.footnote).foregroundStyle(Theme.graphite).fixedSize(horizontal: false, vertical: true).padding(.horizontal, Theme.Space.l)
                }
                .padding(Theme.Space.l)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.page)
            .navigationTitle("New Password")
            .navigationBarTitleDisplayMode(.inline)
            .sheetClose()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!isReady) } }
        }
        .presentationDetents([.medium, .large])
        .onAppear { focus = .site }
    }

    private func field(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .textFieldStyle(.plain)
            .font(.jfBody)
            .foregroundStyle(Theme.ink)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(.horizontal, Theme.Space.l)
            .frame(minHeight: 52)
            .background(Theme.paper, in: .capsule)
    }

    private func save() {
        guard isReady else { return }
        do {
            try Vault.shared.keep(username: username, password: password, site: site)
            dismiss()
        } catch { failure = error.localizedDescription }
    }
}
#endif
