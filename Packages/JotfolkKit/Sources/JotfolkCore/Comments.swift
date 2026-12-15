import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Comments on pages, and the activity they make (mentions, answers). They live on the server
// (see the migration `comments.sql`): the app reads a page's comments when it shows them, and
// hears on the live channel when they change.

/// One comment, or an answer to one.
public struct PageComment: Equatable, Codable, Sendable, Identifiable {
    public var id: UUID
    public var page: UUID
    /// The block it's about, if any, and its words then.
    public var block: UUID?
    public var quote: String
    /// The comment it answers (`nil`: it starts a thread).
    public var parent: UUID?
    public var authorID: String?
    public var authorName: String
    public var body: String
    /// The people it named, who were told.
    public var mentions: [String]
    public var resolvedAt: Date?
    public var createdAt: Date
    public var editedAt: Date?
    /// Deleted, kept only for its answers.
    public var deleted: Bool

    public init(id: UUID = UUID(), page: UUID, block: UUID? = nil, quote: String = "", parent: UUID? = nil,
                authorID: String?, authorName: String, body: String, mentions: [String] = [], resolvedAt: Date? = nil,
                createdAt: Date = .now, editedAt: Date? = nil, deleted: Bool = false) {
        self.id = id
        self.page = page
        self.block = block
        self.quote = quote
        self.parent = parent
        self.authorID = authorID?.lowercased()
        self.authorName = authorName
        self.body = body
        self.mentions = mentions.map { $0.lowercased() }
        self.resolvedAt = resolvedAt
        self.createdAt = createdAt
        self.editedAt = editedAt
        self.deleted = deleted
    }

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let page = row["page"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let created = row["created_at"]?.stringValue.flatMap(SyncDates.date)
        else { return nil }
        self.init(id: id, page: page,
                  block: row["block"]?.stringValue.flatMap(UUID.init(uuidString:)),
                  quote: row["quote"]?.stringValue ?? "",
                  parent: row["parent"]?.stringValue.flatMap(UUID.init(uuidString:)),
                  authorID: row["author_id"]?.stringValue,
                  authorName: row["author_name"]?.stringValue ?? "",
                  body: row["body"]?.stringValue ?? "",
                  mentions: row["mentions"]?.arrayValue?.compactMap(\.stringValue) ?? [],
                  resolvedAt: row["resolved_at"]?.stringValue.flatMap(SyncDates.date),
                  createdAt: created,
                  editedAt: row["edited_at"]?.stringValue.flatMap(SyncDates.date),
                  deleted: row["deleted"]?.boolValue ?? false)
    }
}

/// A comment that starts a thread, with its answers, oldest first.
public struct CommentThread: Equatable, Sendable, Identifiable {
    public var root: PageComment
    public var replies: [PageComment]

    public var id: UUID { root.id }
    public var isResolved: Bool { root.resolvedAt != nil }
    /// When anything last happened in it.
    public var lastActivity: Date { max(root.createdAt, replies.last?.createdAt ?? root.createdAt) }

    /// A page's comments as threads: open ones first, then by when they started. Answers to a
    /// comment that isn't there are left out; a deleted comment with no answers too.
    public static func threads(_ comments: [PageComment]) -> [CommentThread] {
        let roots = comments.filter { $0.parent == nil }
        let byParent = Dictionary(grouping: comments.filter { $0.parent != nil }, by: { $0.parent! })
        return roots.compactMap { root in
            let replies = (byParent[root.id] ?? []).filter { !$0.deleted }.sorted { $0.createdAt < $1.createdAt }
            if root.deleted && replies.isEmpty { return nil }
            return CommentThread(root: root, replies: replies)
        }
        .sorted { ($0.isResolved ? 1 : 0, $0.root.createdAt) < ($1.isResolved ? 1 : 0, $1.root.createdAt) }
    }
}

/// Something that happened to someone: they were named, answered, their page got a comment,
/// or they were given a row of a shared database.
public struct ActivityItem: Equatable, Codable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case mention, reply, comment
        /// Assigned a row: `page` is the row, `pageTitle` its title, `excerpt` its database.
        case assigned
    }

    public var id: UUID
    public var kind: Kind
    /// The comment it is about; none for an assignment.
    public var comment: UUID?
    public var page: UUID
    public var pageTitle: String
    public var actorName: String
    public var excerpt: String
    public var createdAt: Date
    public var readAt: Date?

    public var isUnread: Bool { readAt == nil }

    public init(id: UUID, kind: Kind, comment: UUID?, page: UUID, pageTitle: String, actorName: String, excerpt: String,
                createdAt: Date, readAt: Date? = nil) {
        self.id = id
        self.kind = kind
        self.comment = comment
        self.page = page
        self.pageTitle = pageTitle
        self.actorName = actorName
        self.excerpt = excerpt
        self.createdAt = createdAt
        self.readAt = readAt
    }

    init?(row: JSONValue) {
        let comment = row["comment_id"]?.stringValue.flatMap(UUID.init(uuidString:))
        guard let id = row["id"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let kind = row["kind"]?.stringValue.flatMap(Kind.init(rawValue:)),
              comment != nil || kind == .assigned,
              let page = row["page"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let created = row["created_at"]?.stringValue.flatMap(SyncDates.date)
        else { return nil }
        self.init(id: id, kind: kind, comment: comment, page: page, pageTitle: row["page_title"]?.stringValue ?? "",
                  actorName: row["actor_name"]?.stringValue ?? "", excerpt: row["excerpt"]?.stringValue ?? "",
                  createdAt: created, readAt: row["read_at"]?.stringValue.flatMap(SyncDates.date))
    }
}

/// Naming people in a comment: "@Lucía".
public enum Mentions {
    /// The name being typed after an "@" at the end of `text` ("" right after the "@"), or
    /// `nil` when the end isn't a mention being written.
    public static func typing(in text: String) -> String? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        if at > text.startIndex {
            let before = text[text.index(before: at)]
            guard before.isWhitespace || before.isNewline || "([".contains(before) else { return nil }
        }
        let typed = text[text.index(after: at)...]
        guard typed.count <= 30, !typed.contains(where: { $0.isNewline }), typed.split(separator: " ").count <= 2,
              !typed.hasSuffix("  ")
        else { return nil }
        return String(typed)
    }

    /// `text` with the mention being typed replaced by `name` (and a space after it).
    public static func complete(_ text: String, with name: String) -> String {
        guard typing(in: text) != nil, let at = text.lastIndex(of: "@") else { return text }
        return String(text[..<at]) + "@" + name + " "
    }

    /// The people still named in `text`, of those picked (`picked`: id → name).
    public static func named(in text: String, picked: [String: String]) -> [String] {
        picked.filter { !$0.value.isEmpty && text.contains("@" + $0.value) }.map(\.key).sorted()
    }

    /// The people who match what's typed after "@": by the start of any word of their name,
    /// ignoring case and accents.
    public static func matches<Person>(_ typed: String, in people: [Person], name: (Person) -> String) -> [Person] {
        let query = typed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        guard !query.isEmpty else { return people }
        return people.filter { person in
            let full = name(person).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return full.hasPrefix(query) || full.split(separator: " ").contains { $0.hasPrefix(query) }
        }
    }
}

/// The requests comments use.
public enum CommentsAPI {
    /// A page's comments, oldest first.
    public static func list(_ config: CloudConfig, accessToken: String, page: UUID) -> URLRequest {
        let query = "select=id,page,block,quote,parent,author_id,author_name,body,mentions,resolved_at,created_at,edited_at,deleted"
            + "&page=eq.\(page.uuidString.lowercased())&order=created_at.asc&limit=1000"
        return get(config, accessToken: accessToken, path: "rest/v1/comments", query: query)
    }

    public static func comments(from data: Data) throws -> [PageComment] {
        guard let rows = try JSONValue(data: data).arrayValue else { throw SyncFailure.server(200, "Unexpected answer.") }
        return rows.compactMap(PageComment.init(row:))
    }

    /// How many open threads each page has (for pages shown with a count).
    public static func openCounts(_ config: CloudConfig, accessToken: String) -> URLRequest {
        get(config, accessToken: accessToken, path: "rest/v1/comments",
            query: "select=page&parent=is.null&resolved_at=is.null&deleted=is.false&limit=5000")
    }

    public static func counts(from data: Data) -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for row in (try? JSONValue(data: data))?.arrayValue ?? [] {
            if let page = row["page"]?.stringValue.flatMap(UUID.init(uuidString:)) { counts[page, default: 0] += 1 }
        }
        return counts
    }

    public static func add(_ config: CloudConfig, accessToken: String, share: UUID?, page: UUID, pageTitle: String, block: UUID?,
                           quote: String, parent: UUID?, body: String, mentions: [String]) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "comment_add", [
            "p_share": SyncFields.uuid(share), "p_page": SyncFields.uuid(page), "p_page_title": .string(pageTitle),
            "p_block": SyncFields.uuid(block), "p_quote": .string(quote), "p_parent": SyncFields.uuid(parent),
            "p_body": .string(body), "p_mentions": .array(mentions.map { .string($0.lowercased()) }),
        ])
    }

    public static func edit(_ config: CloudConfig, accessToken: String, comment: UUID, body: String) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "comment_edit", ["p_comment": SyncFields.uuid(comment), "p_body": .string(body)])
    }

    public static func delete(_ config: CloudConfig, accessToken: String, comment: UUID) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "comment_delete", ["p_comment": SyncFields.uuid(comment)])
    }

    public static func resolve(_ config: CloudConfig, accessToken: String, comment: UUID, resolved: Bool) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "comment_resolve", ["p_comment": SyncFields.uuid(comment), "p_resolved": .bool(resolved)])
    }

    /// The latest activity of the account, newest first.
    public static func activity(_ config: CloudConfig, accessToken: String, limit: Int = 50) -> URLRequest {
        get(config, accessToken: accessToken, path: "rest/v1/activity",
            query: "select=id,kind,comment_id,page,page_title,actor_name,excerpt,created_at,read_at&order=created_at.desc&limit=\(limit)")
    }

    public static func activity(from data: Data) throws -> [ActivityItem] {
        guard let rows = try JSONValue(data: data).arrayValue else { throw SyncFailure.server(200, "Unexpected answer.") }
        return rows.compactMap(ActivityItem.init(row:))
    }

    /// Tells people of a shared page they were given a row of one of its databases. The server
    /// tells only people in the share, never the caller.
    public static func assign(_ config: CloudConfig, accessToken: String, share: UUID, row: UUID, rowTitle: String,
                              databaseTitle: String, people: [String]) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "assign_notify", [
            "p_share": SyncFields.uuid(share), "p_row": SyncFields.uuid(row), "p_row_title": .string(rowTitle),
            "p_database_title": .string(databaseTitle), "p_people": .array(people.map { .string($0.lowercased()) }),
        ])
    }

    /// Marks activity seen: these, or all with `nil`.
    public static func markRead(_ config: CloudConfig, accessToken: String, ids: [UUID]?) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "activity_read",
                       ["p_ids": ids.map { .array($0.map { SyncFields.uuid($0) }) } ?? .null])
    }

    private static func get(_ config: CloudConfig, accessToken: String, path: String, query: String) -> URLRequest {
        var components = URLComponents(url: config.url.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.percentEncodedQuery = query
        var request = URLRequest(url: components.url!, timeoutInterval: 30)
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }
}
