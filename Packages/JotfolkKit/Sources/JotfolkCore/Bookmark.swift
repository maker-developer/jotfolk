import Foundation

/// A web link kept on a page: the address and what was read from the page, so the card,
/// search, Jot and exports work offline.
public struct Bookmark: Codable, Equatable, Hashable, Sendable {
    public var url: String
    public var title: String?
    public var site: String?
    public var summary: String?

    public init(url: String, title: String? = nil, site: String? = nil, summary: String? = nil) {
        self.url = url
        self.title = title
        self.site = site
        self.summary = summary
    }

    /// The address with `https://` added when it was typed without a scheme.
    public static func normalized(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: withScheme), let host = url.host(), host.contains(".") else { return nil }
        return url
    }

    /// The YouTube video id of a watch, short or shorts link.
    public var youTubeID: String? {
        guard let components = URLComponents(string: url), let host = components.host?.lowercased() else { return nil }
        if host.hasSuffix("youtu.be") {
            return components.path.split(separator: "/").first.map(String.init)
        }
        guard host.hasSuffix("youtube.com") else { return nil }
        if let id = components.queryItems?.first(where: { $0.name == "v" })?.value { return id }
        let parts = components.path.split(separator: "/")
        if parts.count >= 2, ["shorts", "embed", "live"].contains(parts[0]) { return String(parts[1]) }
        return nil
    }

    /// The host without `www.`, for the card when the page gave no site name.
    public var host: String {
        let host = URLComponents(string: url)?.host ?? url
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
