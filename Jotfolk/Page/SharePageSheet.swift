import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Calls to the server for sharing, with the signed-in account's session.
@MainActor
enum SharingClient {
    static func send(_ make: (CloudConfig, String) -> URLRequest) async throws -> Data {
        let account = CloudAccount.shared
        let token = try await account.accessToken()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: make(account.config, token))
        } catch {
            throw SyncFailure.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw SyncFailure.from(status: status, data: data) }
        return data
    }

    static func message(_ error: Error) -> String {
        guard let failure = error as? SyncFailure else { return error.localizedDescription }
        if case .server(_, let text) = failure, let known = serverMessages[text] { return known }
        return failure.message
    }

    /// The server's messages about sharing, in the person's language.
    private static let serverMessages: [String: String] = [
        "Only the page's owner can invite people.": String(localized: "Only the page's owner can invite people."),
        "Only the page's owner can change roles.": String(localized: "Only the page's owner can change roles."),
        "Only the page's owner can remove people.": String(localized: "Only the page's owner can remove people."),
        "Only the page's owner can change its link.": String(localized: "Only the page's owner can change its link."),
        "Only the page's owner can stop sharing it.": String(localized: "Only the page's owner can stop sharing it."),
        "That email doesn't look right.": String(localized: "That email doesn't look right."),
        "That's you.": String(localized: "That's your own email."),
        "This page isn't shared with you.": String(localized: "This page isn't shared with you."),
        "This link no longer works. Ask for a new one.": String(localized: "This link no longer works. Ask for a new one."),
        "Sign in to open shared pages.": String(localized: "Sign in to open shared pages."),
        "Sign in to share.": String(localized: "Sign in to share pages."),
        "Sign in to comment.": String(localized: "Sign in to comment."),
        "Write something first.": String(localized: "Write something first."),
        "That comment is gone.": String(localized: "That comment is gone."),
        "Only its author can change a comment.": String(localized: "Only its author can change a comment."),
        "Only its author or the page's owner can delete a comment.": String(localized: "Only its author or the page's owner can delete a comment."),
        "You can only view this page.": String(localized: "You can only view this page."),
        "Sign in to publish.": String(localized: "Sign in to publish pages."),
        "Only the page's owner can publish it.": String(localized: "Only the page's owner can publish it."),
    ]

    /// Joins a shared page from a link and opens it once it's here.
    static func join(token: String, appModel: AppModel) async -> String? {
        do {
            let data = try await send { SharingAPI.join($0, accessToken: $1, token: token) }
            guard let joined = SharingAPI.joined(from: data) else { return String(localized: "This link no longer works. Ask for a new one.") }
            await AccountSpaces.shared.current?.sync.sharingChanged()
            appModel.show(.page(joined.root))
            return nil
        } catch {
            return message(error)
        }
    }
}

extension ShareRole {
    var title: LocalizedStringKey {
        switch self {
        case .viewer: "Can view"
        case .commenter: "Can comment"
        case .editor: "Can edit"
        case .owner: "Owner"
        }
    }
}

/// Who a page is shared with, and how: invite by email, a link, change roles, stop sharing.
/// The people it's shared with see it under "Shared with Me".
struct SharePageSheet: View {
    let page: Page
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel

    @State private var email = ""
    @State private var role: ShareRole = .editor
    @State private var people: [SharePerson] = []
    @State private var isWorking = false
    @State private var note: String?
    @State private var failure: String?
    @State private var linkRole: ShareRole = .viewer
    @State private var isConfirmingStop = false
    @State private var isConfirmingLeave = false

    private var sync: AccountSync? { AccountSpaces.shared.current?.sync }
    /// The share this page is in: its own, or one of a page above it.
    private var share: ShareInfo? { sync?.share(of: page) }
    private var isOwner: Bool { share?.isMine ?? true }
    /// Shared through a page above this one: managed there.
    private var sharedFromAbove: Bool { share.map { $0.rootPage != page.uuid } ?? false }

    var body: some View {
        NavigationStack {
            List {
                if !CloudAccount.shared.isSignedIn {
                    Section { Text("Sign in to share pages.").foregroundStyle(Theme.graphite) }
                } else {
                    if sharedFromAbove, let share {
                        Section {
                            Label {
                                Text("Shared as part of “\(rootTitle(share))”")
                            } icon: {
                                GlyphIcon(.users, size: Theme.Icon.m).foregroundStyle(Theme.graphite)
                            }
                        }
                    }
                    if isOwner { inviteSection }
                    peopleSection
                    if isOwner, !sharedFromAbove, share != nil { linkSection }
                    endSection
                }
            }
            .jfGroupedBackground()
            .navigationTitle(Text("Share"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await loadPeople() }
            .confirmationDialog("Stop sharing this page?", isPresented: $isConfirmingStop, titleVisibility: .visible) {
                Button("Stop Sharing", role: .destructive) { Task { await stopSharing() } }
            } message: {
                Text("Everyone loses access. The page stays yours.")
            }
            .confirmationDialog("Leave this page?", isPresented: $isConfirmingLeave, titleVisibility: .visible) {
                Button("Leave", role: .destructive) { Task { await leave() } }
            } message: {
                Text("It goes from your pages. The owner can invite you again.")
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Sections

    private var inviteSection: some View {
        Section {
            HStack(spacing: Theme.Space.s) {
                GlyphIcon(.mail, size: Theme.Icon.m).foregroundStyle(Theme.graphite)
                TextField("Email", text: $email)
                    #if os(iOS)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .onSubmit { Task { await invite() } }
                rolePicker($role)
            }
            Button {
                Task { await invite() }
            } label: {
                Label("Invite", glyph: .users)
            }
            .disabled(!looksLikeEmail || isWorking)
        } header: {
            Text("Invite")
        } footer: {
            if let failure {
                Text(failure).foregroundStyle(Theme.overdue)
            } else if let note {
                Text(note)
            }
        }
    }

    @ViewBuilder
    private var peopleSection: some View {
        if !people.isEmpty {
            Section("People") {
                ForEach(people) { person in
                    personRow(person)
                }
            }
        }
    }

    private var linkSection: some View {
        Section {
            Toggle(isOn: Binding(get: { share?.linkToken != nil }, set: { on in Task { await setLink(on ? linkRole : nil) } })) {
                Label("Anyone with the Link", glyph: .link)
            }
            .tint(Theme.accent)
            .disabled(isWorking)
            if let share, let token = share.linkToken {
                Picker(selection: Binding(get: { share.linkRole ?? .viewer }, set: { new in Task { await setLink(new) } })) {
                    ForEach(ShareRole.given, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("People with the link")
                }
                let link = SharingAPI.webLink(CloudAccount.shared.config, token: token)
                ShareLink(item: link) {
                    Label("Send Link", glyph: .share)
                }
            }
        } header: {
            Text("Link")
        } footer: {
            if share?.linkToken != nil {
                Text("They join with a Jotfolk account.")
            }
        }
    }

    @ViewBuilder
    private var endSection: some View {
        if let share, !sharedFromAbove {
            Section {
                if share.isMine {
                    Button(role: .destructive) { isConfirmingStop = true } label: {
                        Label("Stop Sharing", glyph: .lock)
                    }
                } else {
                    Button(role: .destructive) { isConfirmingLeave = true } label: {
                        Label("Leave", glyph: .logOut)
                    }
                }
            }
        }
    }

    private func personRow(_ person: SharePerson) -> some View {
        HStack(spacing: Theme.Space.s) {
            AccountAvatar(name: person.pending ? person.email : person.name, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(person.name.isEmpty ? person.email : person.name)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if person.pending {
                    Text("Invited")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                } else if !person.email.isEmpty, person.email != person.name {
                    Text(verbatim: person.email)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if person.role == .owner || !isOwner || sharedFromAbove {
                Text(person.role.title)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
            } else {
                Menu {
                    Picker(selection: Binding(get: { person.role }, set: { new in Task { await setRole(person, new) } })) {
                        ForEach(ShareRole.given, id: \.self) { Text($0.title).tag($0) }
                    } label: { EmptyView() }
                    .pickerStyle(.inline)
                    Divider()
                    Button(role: .destructive) { Task { await remove(person) } } label: {
                        Label("Remove", glyph: .trash)
                    }
                } label: {
                    HStack(spacing: 2) {
                        Text(person.role.title)
                        GlyphIcon(.chevronDown, size: Theme.Icon.s)
                    }
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        }
    }

    private func rolePicker(_ selection: Binding<ShareRole>) -> some View {
        Menu {
            Picker(selection: selection) {
                ForEach(ShareRole.given, id: \.self) { Text($0.title).tag($0) }
            } label: { EmptyView() }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 2) {
                Text(selection.wrappedValue.title)
                GlyphIcon(.chevronDown, size: Theme.Icon.s)
            }
            .font(.jfSecondary)
            .foregroundStyle(Theme.graphite)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    /// The shared page's title as it is here now (it may have been renamed since sharing).
    private func rootTitle(_ share: ShareInfo) -> String {
        var current: Page? = page
        while let candidate = current {
            if candidate.uuid == share.rootPage { return candidate.displayTitle }
            current = candidate.parent ?? candidate.rowOf?.hostPage
        }
        return share.title
    }

    private var looksLikeEmail: Bool {
        let text = email.trimmingCharacters(in: .whitespaces)
        guard let at = text.firstIndex(of: "@") else { return false }
        return at > text.startIndex && text[at...].contains(".") && !text.contains(" ")
    }

    // MARK: - Actions

    private func loadPeople() async {
        guard let share else {
            people = []
            return
        }
        if let data = try? await SharingClient.send({ SharingAPI.people($0, accessToken: $1, share: share.id) }),
           let list = try? SharingAPI.people(from: data) {
            people = list
        }
        linkRole = share.linkRole ?? .viewer
    }

    /// The share of this page, made now if it has none yet.
    private func ensureShare() async throws -> UUID {
        if let share { return share.id }
        let data = try await SharingClient.send { SharingAPI.sharePage($0, accessToken: $1, root: page.uuid, title: page.displayTitle) }
        guard let id = SharingAPI.uuid(from: data) else { throw SyncFailure.server(200, String(localized: "Couldn't share the page.")) }
        return id
    }

    private func invite() async {
        guard looksLikeEmail, !isWorking else { return }
        await work {
            let id = try await ensureShare()
            let address = email.trimmingCharacters(in: .whitespaces)
            let data = try await SharingClient.send { SharingAPI.invite($0, accessToken: $1, share: id, email: address, role: role) }
            switch SharingAPI.inviteOutcome(from: data) {
            case .added: note = String(localized: "\(address) can open it now.")
            case .invited: note = String(localized: "\(address) joins when they sign in to Jotfolk with that email.")
            }
            email = ""
        }
    }

    private func setRole(_ person: SharePerson, _ new: ShareRole) async {
        guard let share, new != person.role else { return }
        await work { _ = try await SharingClient.send { SharingAPI.setRole($0, accessToken: $1, share: share.id, person: person, role: new) } }
    }

    private func remove(_ person: SharePerson) async {
        guard let share else { return }
        await work { _ = try await SharingClient.send { SharingAPI.remove($0, accessToken: $1, share: share.id, userID: person.userID, email: person.email) } }
    }

    private func setLink(_ role: ShareRole?) async {
        await work {
            let id = try await ensureShare()
            _ = try await SharingClient.send { SharingAPI.setLink($0, accessToken: $1, share: id, role: role) }
            if let role { linkRole = role }
        }
    }

    private func stopSharing() async {
        guard let share else { return }
        await work { _ = try await SharingClient.send { SharingAPI.stop($0, accessToken: $1, share: share.id) } }
    }

    private func leave() async {
        guard let share, let me = CloudAccount.shared.session?.userID else { return }
        await work {
            _ = try await SharingClient.send { SharingAPI.remove($0, accessToken: $1, share: share.id, userID: me, email: "") }
            dismiss()
            appModel.leave(pageIDs: page.subtreeIDs)
        }
    }

    /// Runs a change, then takes the new state from the server.
    private func work(_ change: () async throws -> Void) async {
        isWorking = true
        failure = nil
        defer { isWorking = false }
        do {
            try await change()
        } catch {
            failure = SharingClient.message(error)
            note = nil
        }
        await sync?.sharingChanged()
        await loadPeople()
    }
}

/// Above a page shared with this account that it can only look at.
struct SharedPageBanner: View {
    let share: ShareInfo

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            GlyphIcon(.eye, size: Theme.Icon.s)
            Text("View only · shared by \(share.ownerName)")
                .lineLimit(1)
        }
        .font(.jfSecondary)
        .foregroundStyle(Theme.graphite)
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.xs + 2)
        .background(Theme.paper, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
    }
}
