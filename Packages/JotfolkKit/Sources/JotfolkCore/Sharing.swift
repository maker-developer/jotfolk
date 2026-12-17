import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Sharing a page with other people. A shared page (and everything under it) stays its owner's:
// on the server its records are the owner's, marked with the share. The people it's shared
// with read them, and editors write them, through `sync_push_v3`. See the migration
// `sharing.sql` for the server's side.

/// What someone can do in a shared page.
public enum ShareRole: String, CaseIterable, Codable, Sendable, Comparable {
    case viewer, commenter, editor, admin, owner

    /// Whether they can change the page.
    public var canEdit: Bool { self >= .editor }

    /// Whether they look after the people in it: invite, change roles, remove, and the link.
    public var canManage: Bool { self >= .admin }

    /// The roles a link gives (a link never makes admins).
    public static let given: [ShareRole] = [.viewer, .commenter, .editor]

    /// The roles this role gives people: the owner also makes admins.
    public var gives: [ShareRole] {
        switch self {
        case .owner: [.viewer, .commenter, .editor, .admin]
        case .admin: ShareRole.given
        default: []
        }
    }

    /// Whether this role changes (or removes) someone with that role: the owner anyone but
    /// themselves, an admin anyone below admin.
    public func canChange(_ other: ShareRole) -> Bool {
        switch self {
        case .owner: other != .owner
        case .admin: other < .admin
        default: false
        }
    }

    private var rank: Int {
        switch self {
        case .viewer: 0
        case .commenter: 1
        case .editor: 2
        case .admin: 3
        case .owner: 4
        }
    }

    public static func < (lhs: ShareRole, rhs: ShareRole) -> Bool { lhs.rank < rhs.rank }
}

/// A shared page, as someone in it sees it.
public struct ShareInfo: Equatable, Codable, Sendable, Identifiable {
    public var id: UUID
    /// The page that is shared (its uuid; everything under it goes with it).
    public var rootPage: UUID
    public var title: String
    public var ownerID: String
    public var ownerName: String
    /// The caller's role.
    public var role: ShareRole
    /// How many people it's shared with, besides the owner.
    public var people: Int
    /// The link, if it's on (only the owner and admins see it).
    public var linkToken: String?
    public var linkRole: ShareRole?

    public var isMine: Bool { role == .owner }

    public init(id: UUID, rootPage: UUID, title: String, ownerID: String, ownerName: String, role: ShareRole, people: Int = 0,
                linkToken: String? = nil, linkRole: ShareRole? = nil) {
        self.id = id
        self.rootPage = rootPage
        self.title = title
        self.ownerID = ownerID.lowercased()
        self.ownerName = ownerName
        self.role = role
        self.people = people
        self.linkToken = linkToken
        self.linkRole = linkRole
    }

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let root = row["root_page"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let owner = row["owner_id"]?.stringValue,
              let role = row["role"]?.stringValue.flatMap(ShareRole.init(rawValue:))
        else { return nil }
        self.init(id: id, rootPage: root, title: row["title"]?.stringValue ?? "", ownerID: owner,
                  ownerName: row["owner_name"]?.stringValue ?? "", role: role,
                  people: SyncFields.int(row["people"]) ?? 0,
                  linkToken: row["link_token"]?.stringValue,
                  linkRole: row["link_role"]?.stringValue.flatMap(ShareRole.init(rawValue:)))
    }
}

/// Someone in a shared page: the owner, a member, or an invite waiting for its account.
public struct SharePerson: Equatable, Sendable, Identifiable {
    public var userID: String?
    public var name: String
    public var email: String
    public var role: ShareRole
    /// Invited by email; joins once that email signs in.
    public var pending: Bool

    public var id: String { userID ?? "invite:" + email }

    public init(userID: String?, name: String, email: String, role: ShareRole, pending: Bool) {
        self.userID = userID?.lowercased()
        self.name = name
        self.email = email
        self.role = role
        self.pending = pending
    }

    init?(row: JSONValue) {
        guard let role = row["role"]?.stringValue.flatMap(ShareRole.init(rawValue:)) else { return nil }
        let email = row["email"]?.stringValue ?? ""
        self.init(userID: row["user_id"]?.stringValue, name: row["name"]?.stringValue ?? email, email: email, role: role,
                  pending: row["pending"]?.boolValue ?? false)
    }
}

/// What an invite did.
public enum ShareInviteOutcome: String, Sendable {
    /// They have an account: they're in.
    case added
    /// No account with that email yet: they join when they sign up with it.
    case invited
}

/// The requests sharing uses.
public enum SharingAPI {
    /// The scheme of links into the app: `jotfolk://share/<token>`.
    public static let scheme = "jotfolk"

    /// The link people open to join a share: the server's page, which opens the app.
    public static func webLink(_ config: CloudConfig, token: String) -> URL {
        config.url.appendingPathComponent("functions/v1/share-link").appending(queryItems: [URLQueryItem(name: "t", value: token)])
    }

    /// The token in a link into the app (`jotfolk://share/<token>`) or in the web link.
    public static func token(in url: URL) -> String? {
        let candidate: String?
        if url.scheme == scheme, url.host == "share" {
            candidate = url.pathComponents.dropFirst().first
        } else if url.path.hasSuffix("/share-link") {
            candidate = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "t" }?.value
        } else {
            candidate = nil
        }
        guard let candidate, !candidate.isEmpty, candidate.count <= 128,
              candidate.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
        else { return nil }
        return candidate
    }

    public static func myShares(_ config: CloudConfig, accessToken: String) -> URLRequest {
        rpc(config, accessToken: accessToken, "my_shares", [:])
    }

    public static func shares(from data: Data) throws -> [ShareInfo] {
        guard let rows = try JSONValue(data: data).arrayValue else { throw SyncFailure.server(200, "Unexpected answer.") }
        return rows.compactMap(ShareInfo.init(row:))
    }

    public static func sharePage(_ config: CloudConfig, accessToken: String, root: UUID, title: String) -> URLRequest {
        rpc(config, accessToken: accessToken, "share_page", ["p_root": SyncFields.uuid(root), "p_title": .string(title)])
    }

    /// Reads an answer that is one uuid.
    public static func uuid(from data: Data) -> UUID? {
        guard let json = try? JSONValue(data: data) else { return nil }
        return json.stringValue.flatMap(UUID.init(uuidString:))
    }

    public static func people(_ config: CloudConfig, accessToken: String, share: UUID) -> URLRequest {
        rpc(config, accessToken: accessToken, "share_people", ["p_share": SyncFields.uuid(share)])
    }

    public static func people(from data: Data) throws -> [SharePerson] {
        guard let rows = try JSONValue(data: data).arrayValue else { throw SyncFailure.server(200, "Unexpected answer.") }
        return rows.compactMap(SharePerson.init(row:))
    }

    public static func invite(_ config: CloudConfig, accessToken: String, share: UUID, email: String, role: ShareRole) -> URLRequest {
        rpc(config, accessToken: accessToken, "share_invite",
            ["p_share": SyncFields.uuid(share), "p_email": .string(email), "p_role": .string(role.rawValue)])
    }

    public static func inviteOutcome(from data: Data) -> ShareInviteOutcome {
        ((try? JSONValue(data: data))?.stringValue).flatMap(ShareInviteOutcome.init(rawValue:)) ?? .added
    }

    /// Changes a member's role, or a pending invite's (by email).
    public static func setRole(_ config: CloudConfig, accessToken: String, share: UUID, person: SharePerson, role: ShareRole) -> URLRequest {
        rpc(config, accessToken: accessToken, "share_set_role",
            ["p_share": SyncFields.uuid(share), "p_user": person.userID.map(JSONValue.string) ?? .null,
             "p_email": .string(person.email), "p_role": .string(role.rawValue)])
    }

    /// Takes someone out (or, for oneself, leaves).
    public static func remove(_ config: CloudConfig, accessToken: String, share: UUID, userID: String?, email: String) -> URLRequest {
        rpc(config, accessToken: accessToken, "share_remove",
            ["p_share": SyncFields.uuid(share), "p_user": userID.map(JSONValue.string) ?? .null, "p_email": .string(email)])
    }

    /// Turns the link on with a role, or off (`nil`). Answers the token.
    public static func setLink(_ config: CloudConfig, accessToken: String, share: UUID, role: ShareRole?) -> URLRequest {
        rpc(config, accessToken: accessToken, "share_set_link",
            ["p_share": SyncFields.uuid(share), "p_role": role.map { .string($0.rawValue) } ?? .null])
    }

    public static func token(from data: Data) -> String? {
        (try? JSONValue(data: data))?.stringValue
    }

    /// Joins through a link. Answers the share and its page: see `joined(from:)`.
    public static func join(_ config: CloudConfig, accessToken: String, token: String) -> URLRequest {
        rpc(config, accessToken: accessToken, "share_join", ["p_token": .string(token)])
    }

    public static func joined(from data: Data) -> (share: UUID, root: UUID)? {
        guard let row = (try? JSONValue(data: data))?.arrayValue?.first,
              let share = row["share_id"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let root = row["root_page"]?.stringValue.flatMap(UUID.init(uuidString:))
        else { return nil }
        return (share, root)
    }

    /// Turns invites sent to this account's email into memberships.
    public static func claimInvites(_ config: CloudConfig, accessToken: String) -> URLRequest {
        rpc(config, accessToken: accessToken, "share_claim_invites", [:])
    }

    public static func stop(_ config: CloudConfig, accessToken: String, share: UUID) -> URLRequest {
        rpc(config, accessToken: accessToken, "share_stop", ["p_share": SyncFields.uuid(share)])
    }

    static func rpc(_ config: CloudConfig, accessToken: String, _ name: String, _ body: [String: JSONValue]) -> URLRequest {
        var request = URLRequest(url: config.url.appendingPathComponent("rest/v1/rpc/\(name)"), timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONValue.object(body).data()
        return request
    }
}

/// Which records of a push go to which share, and how a member's copy of a shared page's top
/// stays as its owner placed it.
public enum ShareRouting {
    /// Splits records by the share each belongs to (`nil`: the account's own, outside any share).
    /// Records of shares the account can't edit are left out.
    public static func split(_ records: [SyncRecord], share: (SyncRecord) -> UUID?, canEdit: (UUID) -> Bool) -> [(share: UUID?, records: [SyncRecord])] {
        var order: [UUID?] = []
        var groups: [UUID?: [SyncRecord]] = [:]
        for record in records {
            let target = record.kind == .conversation ? nil : share(record)
            if let target, !canEdit(target) { continue }
            if groups[target] == nil { order.append(target) }
            groups[target, default: []].append(record)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }

    /// The fields of a shared page's top that are the owner's to place: where it sits in their
    /// pages, and whether it's one of their favorites. A member's push keeps the owner's.
    public static let ownerPlacement = ["parent", "sortKey", "favorite"]

    /// A member's version of the shared page's top, with the owner's placement (from `base`,
    /// the server's version) in place of the member's.
    public static func keepingPlacement(_ data: [String: JSONValue], base: [String: JSONValue]?) -> [String: JSONValue] {
        var data = data
        for field in ownerPlacement {
            data[field] = base?[field] ?? .null
        }
        if base?["favorite"] == nil { data["favorite"] = .bool(false) }
        return data
    }
}
