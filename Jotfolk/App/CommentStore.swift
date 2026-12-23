import Foundation
import Observation
import JotfolkCore

/// The comments of the pages this account has, and its activity (mentions, answers): read from
/// the server when shown and when the live channel says they changed, and kept in a small file
/// so they show without a connection too.
@MainActor
@Observable
final class CommentStore {
    /// Comments by page, as last read.
    private(set) var byPage: [UUID: [PageComment]] = [:]
    /// Open threads by page, for the count shown on a page.
    private(set) var openCounts: [UUID: Int] = [:]
    /// The account's latest activity, newest first.
    private(set) var activity: [ActivityItem] = []

    @ObservationIgnored let userID: String
    @ObservationIgnored private let cacheURL: URL
    @ObservationIgnored private var countsLoadedAt: Date?
    @ObservationIgnored private var activityLoadedAt: Date?

    /// The file that keeps them, in the account's folder.
    static let cacheName = "Comments.json"

    private struct Cache: Codable {
        var byPage: [UUID: [PageComment]]
        var openCounts: [UUID: Int]
        var activity: [ActivityItem]
    }

    init(userID: String, folder: URL) {
        self.userID = userID.lowercased()
        cacheURL = folder.appendingPathComponent(Self.cacheName)
        if let cache = try? JSONDecoder().decode(Cache.self, from: Data(contentsOf: cacheURL)) {
            byPage = cache.byPage
            openCounts = cache.openCounts
            activity = cache.activity
        }
    }

    #if DEBUG
    /// `-shareDemo -pageSheet comments`: a conversation on a page, for screenshots.
    func pretend(on page: UUID) {
        let first = UUID(), second = UUID()
        byPage[page] = [
            PageComment(id: first, page: page, quote: "Enviar el resumen de la reunión semanal", authorID: "c", authorName: "Marta Ruiz", body: "¿Lo mando yo? Ya tengo las notas pasadas a limpio.", createdAt: .now.addingTimeInterval(-7200)),
            PageComment(page: page, parent: first, authorID: "b", authorName: "Andrés Gil", body: "Perfecto, así lo reviso esta tarde.", createdAt: .now.addingTimeInterval(-3600)),
            PageComment(id: second, page: page, authorID: "d", authorName: "Pablo Soto", body: "Falta añadir lo del presupuesto.", createdAt: .now.addingTimeInterval(-600)),
            PageComment(page: page, authorID: "e", authorName: "Clara Vidal", body: "Hecho.", resolvedAt: .now, createdAt: .now.addingTimeInterval(-90_000)),
        ]
    }
    #endif

    func threads(on page: UUID) -> [CommentThread] {
        CommentThread.threads(byPage[page] ?? [])
    }

    /// Open threads on a page.
    func openCount(on page: UUID) -> Int {
        if let comments = byPage[page] { return CommentThread.threads(comments).filter { !$0.isResolved && !$0.root.deleted }.count }
        return openCounts[page] ?? 0
    }

    // MARK: - Reading

    func refresh(page: UUID) async {
        guard let data = try? await SharingClient.send({ CommentsAPI.list($0, accessToken: $1, page: page) }),
              let comments = try? CommentsAPI.comments(from: data)
        else { return }
        if byPage[page] != comments { byPage[page] = comments }
        let open = CommentThread.threads(comments).filter { !$0.isResolved && !$0.root.deleted }.count
        if openCounts[page] != open { openCounts[page] = open == 0 ? nil : open }
        save()
    }

    /// The open-thread counts of every page (at most once a minute unless `force`).
    func refreshCounts(force: Bool = false) async {
        if !force, let countsLoadedAt, Date.now.timeIntervalSince(countsLoadedAt) < 60 { return }
        guard let data = try? await SharingClient.send({ CommentsAPI.openCounts($0, accessToken: $1) }) else { return }
        countsLoadedAt = .now
        let counts = CommentsAPI.counts(from: data)
        if counts != openCounts { openCounts = counts }
        save()
    }

    func refreshActivity(force: Bool = false) async {
        if !force, let activityLoadedAt, Date.now.timeIntervalSince(activityLoadedAt) < 60 { return }
        guard let data = try? await SharingClient.send({ CommentsAPI.activity($0, accessToken: $1) }),
              let items = try? CommentsAPI.activity(from: data)
        else { return }
        activityLoadedAt = .now
        if items != activity { activity = items }
        save()
    }

    // MARK: - Writing

    func add(page: UUID, pageTitle: String, share: UUID?, block: UUID?, quote: String, parent: UUID?, body: String,
             mentions: [String]) async throws {
        _ = try await SharingClient.send {
            CommentsAPI.add($0, accessToken: $1, share: share, page: page, pageTitle: pageTitle, block: block, quote: quote,
                            parent: parent, body: body, mentions: mentions)
        }
        await refresh(page: page)
    }

    func edit(_ comment: PageComment, body: String) async throws {
        _ = try await SharingClient.send { CommentsAPI.edit($0, accessToken: $1, comment: comment.id, body: body) }
        await refresh(page: comment.page)
    }

    func delete(_ comment: PageComment) async throws {
        _ = try await SharingClient.send { CommentsAPI.delete($0, accessToken: $1, comment: comment.id) }
        await refresh(page: comment.page)
    }

    func resolve(_ comment: PageComment, _ resolved: Bool) async throws {
        _ = try await SharingClient.send { CommentsAPI.resolve($0, accessToken: $1, comment: comment.id, resolved: resolved) }
        await refresh(page: comment.page)
    }

    /// Marks activity seen: on a page (when its comments are opened), or all of it.
    func markRead(page: UUID? = nil) async {
        let unread = activity.filter { $0.isUnread && (page == nil || $0.page == page) }
        guard !unread.isEmpty else { return }
        for index in activity.indices where unread.contains(where: { $0.id == activity[index].id }) {
            activity[index].readAt = .now
        }
        save()
        let ids = page == nil ? nil : unread.map(\.id)
        _ = try? await SharingClient.send { CommentsAPI.markRead($0, accessToken: $1, ids: ids) }
    }

    private func save() {
        let cache = Cache(byPage: byPage, openCounts: openCounts, activity: activity)
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: cacheURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
