import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Publishing a page to the web: anyone with its link reads it, without an account. The app
// keeps a piece of HTML of the page in the public bucket `published` (`<slug>.html`), and the
// web shows it. See the migration `publishing.sql` and /web.

/// One of the account's published pages.
public struct PublishedPage: Equatable, Codable, Sendable {
    public var page: UUID
    public var slug: String
    public var updatedAt: Date?

    public init(page: UUID, slug: String, updatedAt: Date? = nil) {
        self.page = page
        self.slug = slug
        self.updatedAt = updatedAt
    }

    init?(row: JSONValue) {
        guard let page = row["page"]?.stringValue.flatMap(UUID.init(uuidString:)),
              let slug = row["slug"]?.stringValue, PublishingAPI.isSlug(slug)
        else { return nil }
        self.init(page: page, slug: slug, updatedAt: row["updated_at"]?.stringValue.flatMap(SyncDates.date))
    }
}

public enum PublishingAPI {
    /// Where published pages are read.
    public static let site = URL(string: "https://jotfolk-web.flow-api.workers.dev")!
    public static let bucket = "published"
    /// The biggest copy the server keeps (the bucket's limit).
    public static let maxBytes = 25 * 1024 * 1024

    /// The link people open: `<site>/p/<slug>`.
    public static func webLink(slug: String) -> URL {
        site.appendingPathComponent("p").appendingPathComponent(slug)
    }

    /// Slugs are 20 lowercase hex characters.
    public static func isSlug(_ text: String) -> Bool {
        text.count == 20 && text.allSatisfy { $0.isASCII && $0.isHexDigit && !$0.isUppercase }
    }

    public static func mine(_ config: CloudConfig, accessToken: String) -> URLRequest {
        var request = URLRequest(
            url: URL(string: config.url.appendingPathComponent("rest/v1/published_pages").absoluteString + "?select=page,slug,updated_at")!,
            timeoutInterval: 30
        )
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }

    public static func pages(from data: Data) throws -> [PublishedPage] {
        guard let rows = try JSONValue(data: data).arrayValue else { throw SyncFailure.server(200, "Unexpected answer.") }
        return rows.compactMap(PublishedPage.init(row:))
    }

    /// Publishes a page, or notes that it changed. Answers its slug: see `slug(from:)`.
    public static func publish(_ config: CloudConfig, accessToken: String, page: UUID, title: String) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "publish_page", ["p_page": SyncFields.uuid(page), "p_title": .string(title)])
    }

    public static func slug(from data: Data) -> String? {
        ((try? JSONValue(data: data))?.stringValue).flatMap { isSlug($0) ? $0 : nil }
    }

    /// Stores the page's copy, replacing the one before.
    public static func upload(_ config: CloudConfig, accessToken: String, slug: String, html: String) -> URLRequest {
        var request = object(config, accessToken: accessToken, slug: slug)
        request.httpMethod = "POST"
        request.setValue("true", forHTTPHeaderField: "x-upsert")
        request.setValue("max-age=30", forHTTPHeaderField: "cache-control")
        request.setValue("text/plain;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(html.utf8)
        return request
    }

    /// Removes the page's copy (before `stop`, while the server still knows it's the owner's).
    public static func remove(_ config: CloudConfig, accessToken: String, slug: String) -> URLRequest {
        var request = object(config, accessToken: accessToken, slug: slug)
        request.httpMethod = "DELETE"
        return request
    }

    public static func stop(_ config: CloudConfig, accessToken: String, page: UUID) -> URLRequest {
        SharingAPI.rpc(config, accessToken: accessToken, "publish_stop", ["p_page": SyncFields.uuid(page)])
    }

    private static func object(_ config: CloudConfig, accessToken: String, slug: String) -> URLRequest {
        var request = URLRequest(url: config.url.appendingPathComponent("storage/v1/object/\(bucket)/\(slug).html"), timeoutInterval: 120)
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return request
    }
}
