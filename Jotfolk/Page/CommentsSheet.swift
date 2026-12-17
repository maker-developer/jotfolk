import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// A page's comments: threads (open first), answers, resolving, and writing one, maybe about a
/// block and naming people with "@".
struct CommentsSheet: View {
    let page: Page
    var start: PageEditor.CommentRequest?

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var replyingTo: PageComment?
    @State private var editing: PageComment?
    /// The block a new comment is about, and its words.
    @State private var block: UUID?
    @State private var quote = ""
    /// People named so far (id → name).
    @State private var picked: [String: String] = [:]
    @State private var people: [SharePerson] = []
    @State private var failure: String?
    @State private var isSending = false
    @State private var showsResolved = false
    @FocusState private var isWriting: Bool

    private var sync: AccountSync? { AccountSpaces.shared.current?.sync }
    private var store: CommentStore? { sync?.comments }
    private var share: ShareInfo? { sync?.share(of: page) }
    private var me: String { CloudAccount.shared.session?.userID.lowercased() ?? "" }
    /// Viewers read comments; everyone else writes them too.
    private var canComment: Bool { CloudAccount.shared.isSignedIn && (share?.role ?? .owner) != .viewer }
    private var isPageOwner: Bool { share?.isMine ?? true }

    private var threads: [CommentThread] { store?.threads(on: page.uuid) ?? [] }
    private var openThreads: [CommentThread] { threads.filter { !$0.isResolved } }
    private var resolvedThreads: [CommentThread] { threads.filter(\.isResolved) }

    /// The people who can be named: everyone else on the shared page.
    private var mentionable: [SharePerson] {
        people.filter { $0.userID != nil && $0.userID != me && !$0.pending }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                content
                composer
            }
            .background(Theme.page)
            .navigationTitle(Text("Comments"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            block = start?.blockID
            quote = start?.quote ?? ""
            if start?.blockID != nil, canComment { isWriting = true }
            await store?.refresh(page: page.uuid)
            await store?.markRead(page: page.uuid)
            if let share, let data = try? await SharingClient.send({ SharingAPI.people($0, accessToken: $1, share: share.id) }) {
                people = (try? SharingAPI.people(from: data)) ?? []
            }
        }
    }

    // MARK: - Threads

    @ViewBuilder
    private var content: some View {
        if threads.isEmpty {
            VStack(spacing: Theme.Space.s) {
                InkMark(.sky, glyph: .message, size: 48, splashes: false)
                    .padding(.bottom, Theme.Space.xs)
                Text("No comments yet")
                    .font(.jfBody)
                    .foregroundStyle(Theme.ink)
                if canComment, share != nil {
                    Text("Type @ to name someone. They'll see it in their bell.")
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(Theme.Space.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Space.m) {
                    ForEach(openThreads) { thread in
                        threadCard(thread)
                    }
                    if !resolvedThreads.isEmpty {
                        Button {
                            withAnimation(Theme.Motion.quick) { showsResolved.toggle() }
                        } label: {
                            HStack(spacing: Theme.Space.xs) {
                                GlyphIcon(.check, size: Theme.Icon.s)
                                Text(showsResolved ? "Hide Resolved" : "Show \(resolvedThreads.count) Resolved")
                            }
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                        }
                        .buttonStyle(.pressable)
                        .padding(.top, Theme.Space.xs)
                        if showsResolved {
                            ForEach(resolvedThreads) { thread in
                                threadCard(thread)
                                    .opacity(0.7)
                            }
                        }
                    }
                }
                .padding(Theme.Space.l)
            }
        }
    }

    private func threadCard(_ thread: CommentThread) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if !thread.root.quote.isEmpty {
                HStack(spacing: Theme.Space.s) {
                    // The words it is about, marked with a stroke of Pages' sky.
                    RoundedRectangle(cornerRadius: 1.5).fill(InkPaint.sky.fill).frame(width: 3)
                    Text(thread.root.quote)
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(2)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            commentRow(thread.root)
            ForEach(thread.replies) { reply in
                commentRow(reply)
                    .padding(.leading, Theme.Space.l)
            }
            if canComment {
                HStack(spacing: Theme.Space.l) {
                    Button {
                        beginReply(to: thread.root)
                    } label: {
                        Label("Reply", glyph: .reply)
                    }
                    Button {
                        Task { await run { try await store?.resolve(thread.root, !thread.isResolved) } }
                    } label: {
                        Label(thread.isResolved ? "Reopen" : "Resolve", glyph: .check)
                    }
                    Spacer(minLength: 0)
                }
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .buttonStyle(.pressable)
                .padding(.top, Theme.Space.xxs)
            }
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay {
            if replyingTo?.id == thread.root.id {
                RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.accent, lineWidth: 1)
            }
        }
    }

    private func commentRow(_ comment: PageComment) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            AccountAvatar(name: comment.authorName.isEmpty ? "?" : comment.authorName, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Space.xs) {
                    Text(comment.authorName.isEmpty ? String(localized: "Someone") : comment.authorName)
                        .font(.jfSecondary.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Text(comment.createdAt, format: .relative(presentation: .named))
                        .font(.jfSecondary)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                    if comment.editedAt != nil {
                        Text("· edited")
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                    }
                    Spacer(minLength: 0)
                    if !comment.deleted, comment.authorID == me || isPageOwner {
                        Menu {
                            if comment.authorID == me {
                                Button { beginEdit(comment) } label: { Label("Edit", glyph: .pencil) }
                            }
                            Button(role: .destructive) {
                                Task { await run { try await store?.delete(comment) } }
                            } label: { Label("Delete", glyph: .trash) }
                        } label: {
                            GlyphIcon(.moreHorizontal, size: Theme.Icon.s)
                                .foregroundStyle(Theme.graphite)
                                .frame(width: 24, height: 20)
                                .contentShape(.rect)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }
                if comment.deleted {
                    Text("Comment deleted")
                        .font(.jfBody)
                        .italic()
                        .foregroundStyle(Theme.graphite)
                } else {
                    Text(styled(comment))
                        .font(.jfBody)
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The words of a comment with the people it names in bold (this account in the accent).
    private func styled(_ comment: PageComment) -> AttributedString {
        var text = AttributedString(comment.body)
        for person in people where comment.mentions.contains(person.userID ?? "") && !person.name.isEmpty {
            var searchStart = text.startIndex
            while let range = text[searchStart...].range(of: "@" + person.name) {
                text[range].font = .jfBody.weight(.semibold)
                if person.userID == me { text[range].foregroundColor = Theme.accent }
                searchStart = range.upperBound
            }
        }
        return text
    }

    // MARK: - Writing

    @ViewBuilder
    private var composer: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if let failure {
                Text(failure)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.overdue)
            }
            if !canComment {
                Text("You can read the comments on this page.")
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else {
                if let context = composingContext {
                    HStack(spacing: Theme.Space.xs) {
                        Text(context)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Button {
                            clearContext()
                        } label: {
                            GlyphIcon(.minus, size: Theme.Icon.s)
                                .frame(width: 24, height: 24)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(Text("Cancel"))
                    }
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                }
                if let typed = Mentions.typing(in: draft), !mentionable.isEmpty {
                    let matches = Mentions.matches(typed, in: mentionable, name: \.name)
                    if !matches.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Theme.Space.s) {
                                ForEach(matches) { person in
                                    Button {
                                        draft = Mentions.complete(draft, with: person.name)
                                        if let id = person.userID { picked[id] = person.name }
                                    } label: {
                                        HStack(spacing: Theme.Space.xs) {
                                            AccountAvatar(name: person.name, size: 18)
                                            Text(person.name).lineLimit(1)
                                        }
                                        .font(.jfSecondary)
                                        .foregroundStyle(Theme.ink)
                                        .padding(.horizontal, Theme.Space.s)
                                        .padding(.vertical, Theme.Space.xs)
                                        .background(Theme.paper, in: Capsule())
                                    }
                                    .buttonStyle(.pressable)
                                }
                            }
                        }
                    }
                }
                HStack(alignment: .bottom, spacing: Theme.Space.s) {
                    TextField(replyingTo == nil ? "Add a comment" : "Reply", text: $draft, axis: .vertical)
                        .lineLimit(1...5)
                        .focused($isWriting)
                        .padding(.horizontal, Theme.Space.m)
                        .padding(.vertical, Theme.Space.s)
                        .background(Theme.paper, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                    Button {
                        Task { await send() }
                    } label: {
                        GlyphIcon(.send, size: Theme.Icon.m)
                            .foregroundStyle(canSend ? Theme.onAccent : Theme.graphite)
                            .frame(width: Theme.Control.regular, height: Theme.Control.regular)
                            .background(canSend ? Theme.accent : Theme.paper, in: Circle())
                    }
                    .buttonStyle(.pressable)
                    .disabled(!canSend)
                    .accessibilityLabel(Text("Send"))
                }
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m)
        .background(Theme.page)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 0.5) }
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending
    }

    /// What the comment being written is: an answer, a change, or about a block.
    private var composingContext: String? {
        if editing != nil { return String(localized: "Editing your comment") }
        if let replyingTo {
            let name = replyingTo.authorName.isEmpty ? String(localized: "Someone") : replyingTo.authorName
            return String(localized: "Replying to \(name)")
        }
        if block != nil, !quote.isEmpty { return String(localized: "On “\(quote)”") }
        return nil
    }

    private func clearContext() {
        if editing != nil { draft = "" }
        editing = nil
        replyingTo = nil
        block = nil
        quote = ""
    }

    private func beginReply(to root: PageComment) {
        editing = nil
        replyingTo = root
        isWriting = true
    }

    private func beginEdit(_ comment: PageComment) {
        replyingTo = nil
        editing = comment
        draft = comment.body
        isWriting = true
    }

    private func send() async {
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        await run {
            if let editing {
                try await store?.edit(editing, body: body)
            } else {
                try await store?.add(page: page.uuid, pageTitle: page.displayTitle, share: share?.id,
                                     block: replyingTo == nil ? block : nil, quote: replyingTo == nil ? quote : "",
                                     parent: replyingTo?.id, body: body, mentions: Mentions.named(in: body, picked: picked))
            }
            draft = ""
            picked = [:]
            clearContext()
        }
    }

    private func run(_ action: () async throws -> Void) async {
        isSending = true
        failure = nil
        defer { isSending = false }
        do {
            try await action()
        } catch {
            failure = SharingClient.message(error)
        }
    }
}

/// How many open comment threads a page has, next to when it was edited. Opens them.
struct CommentCount: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                GlyphIcon(.message, size: Theme.Icon.s)
                Text("\(count)")
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("\(count) comments"))
    }
}
