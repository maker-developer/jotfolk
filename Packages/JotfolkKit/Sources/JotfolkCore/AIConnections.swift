import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Connect AI: other AI apps (Claude, ChatGPT, …) read a person's pages through a private
// link to Jotfolk's MCP server, `<site>/mcp/<key>`. The person makes and removes links in
// Account; the server keeps only a hash of each key, so a link is shown whole only once, when
// it is made. A link reads unless it was made to edit, when the app can also add pages and
// to-dos. See supabase/migrations/20261222120000_mcp_keys.sql, 20261223120000_mcp_write.sql
// and web/src/mcp.js.

/// One of the account's AI links, as the server lists it (never its key).
public struct AIConnection: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// The key's first characters, to tell links apart.
    public var hint: String
    public var createdAt: Date
    public var lastUsedAt: Date?
    /// Whether the app can add pages and to-dos, not only read.
    public var canWrite: Bool

    public init(id: UUID, name: String, hint: String, createdAt: Date, lastUsedAt: Date? = nil, canWrite: Bool = false) {
        self.id = id
        self.name = name
        self.hint = hint
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
        self.canWrite = canWrite
    }

    init?(row: JSONValue) {
        guard let id = row["id"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let name = row["name"]?.stringValue,
              let created = row["created_at"]?.stringValue.flatMap(AIConnectionsAPI.date)
        else { return nil }
        self.init(
            id: id,
            name: name,
            hint: row["hint"]?.stringValue ?? "",
            createdAt: created,
            lastUsedAt: row["last_used_at"]?.stringValue.flatMap(AIConnectionsAPI.date),
            canWrite: row["can_write"]?.boolValue ?? false
        )
    }
}

/// A link just made: the only time its key is known.
public struct NewAIConnection: Equatable, Sendable {
    public var id: UUID
    public var link: URL
}

/// The AI apps a link can be made for, each with how to add it there.
public enum AIApp: String, CaseIterable, Identifiable, Sendable {
    case claude, chatGPT, other

    public var id: String { rawValue }

    /// The link's name on the server, and in Account.
    public var linkName: String {
        switch self {
        case .claude: "Claude"
        case .chatGPT: "ChatGPT"
        case .other: "MCP"
        }
    }
}

public enum AIConnectionsAPI {
    /// Most links a person can have at once (the server holds the same limit).
    public static let limit = 10

    /// The link an AI app connects to.
    public static func link(key: String) -> URL? {
        guard isKey(key) else { return nil }
        return PublishingAPI.site.appendingPathComponent("mcp").appendingPathComponent(key)
    }

    /// 64 lowercase hex characters.
    public static func isKey(_ text: String) -> Bool {
        text.count == 64 && text.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
    }

    public static func create(_ config: CloudConfig, accessToken: String, name: String, canWrite: Bool = false) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "mcp_key_create", ["p_name": .string(name), "p_write": .bool(canWrite)])
    }

    /// The new link's id and key, from `create`'s answer.
    public static func created(from data: Data) throws -> NewAIConnection {
        let answer = try JSONValue(data: data)
        guard let id = answer["id"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let key = answer["key"]?.stringValue, let link = link(key: key)
        else { throw SyncFailure.server(200, "Unexpected answer.") }
        return NewAIConnection(id: id, link: link)
    }

    public static func revoke(_ config: CloudConfig, accessToken: String, id: UUID) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "mcp_key_revoke", ["p_id": SyncFields.uuid(id)])
    }

    public static func list(_ config: CloudConfig, accessToken: String) -> URLRequest {
        let path = "mcp_keys?select=id,name,hint,created_at,last_used_at,can_write&order=created_at.desc"
        var request = URLRequest(url: URL(string: config.url.appendingPathComponent("rest/v1").absoluteString + "/" + path)!, timeoutInterval: 30)
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    public static func connections(from data: Data) throws -> [AIConnection] {
        guard let rows = try JSONValue(data: data).arrayValue else { throw SyncFailure.server(200, "Unexpected answer.") }
        return rows.compactMap(AIConnection.init(row:))
    }

    /// A Postgres timestamp as PostgREST writes it (`2026-12-15T10:00:00.123456+00:00`).
    static func date(_ text: String) -> Date? {
        // Foundation's parser takes at most milliseconds: keep three digits of the fraction.
        var trimmed = text
        if let range = trimmed.range(of: #"\.[0-9]+"#, options: .regularExpression) {
            let digits = trimmed[range].dropFirst()
            trimmed.replaceSubrange(range, with: "." + String((digits + "000").prefix(3)))
        }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: trimmed) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: trimmed)
    }

    /// The page a `jotfolk://page/<id>` link opens (the links AI apps cite pages by).
    public static func pageID(in url: URL) -> UUID? {
        guard url.scheme == SharingAPI.scheme, url.host == "page" else { return nil }
        return url.pathComponents.dropFirst().first.flatMap(UUID.init(uuidString:))
    }
}
