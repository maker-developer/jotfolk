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
        "Only the page's owner and admins can invite people.": String(localized: "Only the page's owner and admins can invite people."),
        "Only the page's owner and admins can change roles.": String(localized: "Only the page's owner and admins can change roles."),
        "Only the page's owner and admins can remove people.": String(localized: "Only the page's owner and admins can remove people."),
        "Only the page's owner and admins can change its link.": String(localized: "Only the page's owner and admins can change its link."),
        "Only the page's owner can make admins.": String(localized: "Only the page's owner can make admins."),
        "Only the page's owner can make or change admins.": String(localized: "Only the page's owner can make or change admins."),
        "Only the page's owner can remove an admin.": String(localized: "Only the page's owner can remove an admin."),
        "They own this page.": String(localized: "They own this page."),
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
        case .admin: "Admin"
        case .owner: "Owner"
        }
    }
}

/// Who a page is shared with, and how: invite by email, a link, change roles, stop sharing.
/// The people it's shared with see it in Projects, among their own.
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
    /// The caller's role here: a page not shared yet is theirs.
    private var myRole: ShareRole {
        #if DEBUG
        if Self.isDemo { return .owner }
        #endif
        return share?.role ?? .owner
    }
    private var isSignedIn: Bool {
        #if DEBUG
        if Self.isDemo { return true }
        #endif
        return CloudAccount.shared.isSignedIn
    }
    /// Shared through a page above this one: managed there.
    private var sharedFromAbove: Bool { share.map { $0.rootPage != page.uuid } ?? false }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xl) {
                    if !isSignedIn {
                        Text("Sign in to share pages.")
                            .font(.jfBody)
                            .foregroundStyle(Theme.graphite)
                    } else {
                        if sharedFromAbove, let share {
                            Text("Shared as part of “\(rootTitle(share))”")
                                .font(.jfSecondary)
                                .foregroundStyle(Theme.graphite)
                        }
                        if myRole.canManage { invitation }
                        if !people.isEmpty {
                            VStack(spacing: 0) { ForEach(people) { personRow($0) } }
                                .transition(.opacity)
                        }
                        if myRole.canManage, !sharedFromAbove, share != nil { linkRows }
                        endRow
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.m)
                .padding(.bottom, Theme.Space.xxl)
                .frame(maxWidth: .infinity)
                .animation(Theme.Motion.standard, value: people)
                .animation(Theme.Motion.standard, value: share?.linkToken)
                .animation(Theme.Motion.quick, value: note)
                .animation(Theme.Motion.quick, value: failure)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
            .navigationTitle(Text("Share"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .sheetClose()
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

    // MARK: - Parts

    /// Who to invite and what they may do, in one field; the arrow sends it once it's an address.
    private var invitation: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.s) {
                TextField("Invite by email", text: $email)
                    .textFieldStyle(.plain)
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    #if os(iOS)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit { Task { await invite() } }
                roleMenu(role, gives: myRole.gives) { role = $0 }
                if looksLikeEmail {
                    Button { Task { await invite() } } label: {
                        ZStack {
                            GlyphIcon(.arrowUp, size: Theme.Icon.m, weight: 2.2).opacity(isWorking ? 0 : 1)
                            if isWorking { ProgressView().controlSize(.small).tint(Theme.onAccent) }
                        }
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: Theme.Control.regular, height: Theme.Control.regular)
                        .background(Theme.accent, in: .circle)
                    }
                    .buttonStyle(.pressable)
                    .disabled(isWorking)
                    .accessibilityLabel(Text("Invite"))
                    .transition(.scale(scale: 0.6).combined(with: .opacity).jfMotion())
                }
            }
            .padding(.leading, Theme.Space.l)
            .padding(.trailing, looksLikeEmail ? Theme.Space.s : Theme.Space.l)
            .frame(minHeight: 52)
            .background(Theme.paper, in: .capsule)
            .animation(Theme.Motion.quick, value: looksLikeEmail)
            Group {
                if let failure {
                    Text(verbatim: failure).foregroundStyle(Theme.overdue)
                } else if let note {
                    Text(verbatim: note)
                } else if role == .admin {
                    Text("Admins edit, invite and remove people, and manage the link. Only you make admins.")
                }
            }
            .font(.footnote)
            .foregroundStyle(Theme.graphite)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Theme.Space.l)
            .transition(.opacity)
        }
    }

    private var linkRows: some View {
        AccountGroup {
            SettingsToggle(Text("Anyone with the Link"), subtitle: Text("They join with a Jotfolk account."),
                           isOn: Binding(get: { share?.linkToken != nil }, set: { on in Task { await setLink(on ? linkRole : nil) } }))
                .disabled(isWorking)
            if let share, let token = share.linkToken {
                SettingsRow(Text("What They Can Do")) {
                    roleMenu(share.linkRole ?? .viewer, gives: ShareRole.given) { new in Task { await setLink(new) } }
                }
                .transition(.opacity)
                ShareLink(item: SharingAPI.webLink(CloudAccount.shared.config, token: token)) {
                    SettingsRow(Text("Send Link").foregroundColor(Theme.accent)) {
                        GlyphIcon(.upload, size: Theme.Icon.m).foregroundStyle(Theme.accent)
                    }
                }
                .buttonStyle(.pressableRow)
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var endRow: some View {
        if let share, !sharedFromAbove {
            if share.isMine {
                SettingsAction(Text("Stop Sharing"), isDestructive: true) { isConfirmingStop = true }
            } else {
                SettingsAction(Text("Leave"), isDestructive: true) { isConfirmingLeave = true }
            }
        }
    }

    private func personRow(_ person: SharePerson) -> some View {
        HStack(spacing: Theme.Space.m) {
            AccountAvatar(name: person.name.isEmpty ? person.email : person.name, size: 36, userID: person.userID ?? person.email)
                .opacity(person.pending ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: person.name.isEmpty ? person.email : person.name)
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Group {
                    if person.pending {
                        Text("Invited")
                    } else if !person.email.isEmpty, person.email != person.name {
                        Text(verbatim: person.email)
                    }
                }
                .font(.footnote)
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            if sharedFromAbove || person.pending == false && person.userID == CloudAccount.shared.session?.userID
                || !myRole.canChange(person.role) {
                Text(person.role.title)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
            } else {
                roleMenu(person.role, gives: myRole.gives, remove: { Task { await remove(person) } }) { new in
                    Task { await setRole(person, new) }
                }
            }
        }
        .frame(minHeight: 56)
    }

    /// What someone may do, to change from its own words.
    private func roleMenu(_ current: ShareRole, gives: [ShareRole], remove: (() -> Void)? = nil, pick: @escaping (ShareRole) -> Void) -> some View {
        Menu {
            Picker(selection: Binding(get: { current }, set: pick)) {
                ForEach(gives, id: \.self) { Text($0.title).tag($0) }
            } label: { EmptyView() }
            .pickerStyle(.inline)
            if let remove {
                Divider()
                Button(role: .destructive, action: remove) { Label("Remove", glyph: .trash) }
            }
        } label: {
            HStack(spacing: 3) {
                Text(current.title)
                GlyphIcon(.chevronDown, size: Theme.Icon.xs)
            }
            .font(.jfSecondary)
            .foregroundStyle(Theme.graphite)
            .frame(minHeight: Theme.Control.touch)
            .contentShape(.rect)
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
        #if DEBUG
        if Self.isDemo {
            people = Self.demoTeam
            return
        }
        #endif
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
        #if DEBUG
        if Self.isDemo { return }
        #endif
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

#if DEBUG
extension SharePageSheet {
    /// `-shareDemo`: the sheet as the owner of a design team's space, with no account and no
    /// server, for screenshots.
    static var isDemo: Bool { ProcessInfo.processInfo.arguments.contains("-shareDemo") }

    static let demoTeam: [SharePerson] = [
        SharePerson(userID: "a", name: "Lucía Martín", email: "lucia@estudio.com", role: .owner, pending: false),
        SharePerson(userID: "b", name: "Andrés Gil", email: "andres@estudio.com", role: .admin, pending: false),
        SharePerson(userID: "c", name: "Marta Ruiz", email: "marta@estudio.com", role: .editor, pending: false),
        SharePerson(userID: "d", name: "Pablo Soto", email: "pablo@estudio.com", role: .editor, pending: false),
        SharePerson(userID: "e", name: "Clara Vidal", email: "clara@cliente.com", role: .commenter, pending: false),
        SharePerson(userID: nil, name: "", email: "nuevo@estudio.com", role: .viewer, pending: true),
    ]
}
#endif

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
