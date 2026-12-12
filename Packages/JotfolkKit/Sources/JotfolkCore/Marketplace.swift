import Foundation

/// Text in several languages, as a catalog sends it: `{"en": "Planner", "es": "Agenda"}`.
public struct LocalizedText: Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public var values: [String: String]

    public init(_ values: [String: String]) { self.values = values }
    public init(stringLiteral value: String) { values = ["en": value] }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self) {
            values = ["en": text]
        } else {
            values = try container.decode([String: String].self)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }

    /// The text in the first of `languages` it has, else English, else any.
    public func value(for languages: [String] = Locale.preferredLanguages) -> String {
        for language in languages {
            let code = String(language.prefix(2))
            if let text = values[code] { return text }
        }
        return values["en"] ?? values.values.first ?? ""
    }
}

/// The shelves of the marketplace.
public enum MarketplaceCategory: String, Codable, CaseIterable, Sendable {
    case study, planners, work, life
}

/// One template for sale (or free) in the marketplace.
///
/// Items arrive as data, from the catalog bundled with the app today and from a server later,
/// so new templates need no app update. Paid items carry the App Store product that unlocks
/// them; free ones have none.
public struct MarketplaceItem: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: LocalizedText
    public var subtitle: LocalizedText
    public var summary: LocalizedText
    public var creator: String
    public var category: MarketplaceCategory
    public var tags: [String]
    /// The App Store product that unlocks it; `nil` = free.
    public var productID: String?
    /// The price to show before the App Store answers (in US dollars).
    public var price: Decimal?
    public var isNew: Bool
    public var isFeatured: Bool
    public var likes: Int
    /// The colour pair of its cover: one of `MarketplaceItem.palettes`.
    public var palette: String
    public var icon: String
    public var highlights: [LocalizedText]
    public var template: Template

    public var isFree: Bool { productID == nil }

    /// The page the item adds, with its text in every language it ships in.
    public struct Template: Codable, Hashable, Sendable {
        public var title: LocalizedText
        public var blocks: [Block]

        public struct Block: Codable, Hashable, Sendable {
            public var type: BlockType
            public var text: LocalizedText
            public var indent: Int
            public var isChecked: Bool
            /// For tables: rows of cells, each cell localized.
            public var rows: [[LocalizedText]]?

            public init(_ type: BlockType, _ text: LocalizedText = "", indent: Int = 0, isChecked: Bool = false, rows: [[LocalizedText]]? = nil) {
                self.type = type
                self.text = text
                self.indent = indent
                self.isChecked = isChecked
                self.rows = rows
            }

            enum CodingKeys: String, CodingKey { case type, text, indent, isChecked = "checked", rows }

            public init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                type = try c.decode(BlockType.self, forKey: .type)
                text = try c.decodeIfPresent(LocalizedText.self, forKey: .text) ?? ""
                indent = try c.decodeIfPresent(Int.self, forKey: .indent) ?? 0
                isChecked = try c.decodeIfPresent(Bool.self, forKey: .isChecked) ?? false
                rows = try c.decodeIfPresent([[LocalizedText]].self, forKey: .rows)
            }
        }
    }

    /// The item's page as a template in `languages`, ready to apply.
    public func pageTemplate(languages: [String] = Locale.preferredLanguages) -> PageTemplate {
        PageTemplate(
            id: Self.templateID(for: id),
            name: name.value(for: languages),
            icon: icon,
            title: template.title.value(for: languages),
            blocks: template.blocks.map { block in
                TemplateBlock(
                    block.type,
                    block.text.value(for: languages),
                    indent: block.indent,
                    isChecked: block.isChecked,
                    table: block.rows.map { TableContent(rows: $0.map { $0.map { $0.value(for: languages) } }) }
                )
            },
            isBuiltIn: true
        )
    }

    /// A stable template id per item, so applying it twice is the same template.
    static func templateID(for id: String) -> UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        for (index, byte) in id.utf8.enumerated() { bytes[index % 16] = bytes[index % 16] &* 31 &+ byte }
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

/// What the marketplace sells, in shelves.
public struct MarketplaceCatalog: Codable, Sendable {
    public var version: Int
    public var items: [MarketplaceItem]

    public init(version: Int = 1, items: [MarketplaceItem]) {
        self.version = version
        self.items = items
    }

    public static func decode(_ data: Data) throws -> MarketplaceCatalog {
        let decoder = JSONDecoder()
        return try decoder.decode(MarketplaceCatalog.self, from: data)
    }

    /// Items whose name, creator, tags or summary contain `query`.
    public func search(_ query: String, languages: [String] = Locale.preferredLanguages) -> [MarketplaceItem] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return items }
        return items.filter { item in
            [item.name.value(for: languages), item.subtitle.value(for: languages), item.creator,
             item.summary.value(for: languages), item.tags.joined(separator: " ")]
                .contains { $0.localizedStandardContains(query) }
        }
    }
}
