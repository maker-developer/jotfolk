import Foundation

/// A starting point for a page: an icon, an optional title and blocks of text. Built-in
/// templates come with the app; the person's own are saved from their pages.
public struct PageTemplate: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var icon: String?
    /// The title a page gets when it has none yet. `{date}` becomes today's date.
    public var title: String
    public var blocks: [TemplateBlock]
    public var isBuiltIn: Bool

    public init(id: UUID = UUID(), name: String, icon: String? = nil, title: String = "", blocks: [TemplateBlock], isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.icon = icon
        self.title = title
        self.blocks = blocks
        self.isBuiltIn = isBuiltIn
    }

    /// The title with `{date}` filled in.
    public func title(date: String) -> String {
        title.replacingOccurrences(of: "{date}", with: date)
    }
}

/// One block of a template. Pictures, drawings, PDFs and dates are not kept: a template is
/// the shape of a page, not its content.
public struct TemplateBlock: Codable, Hashable, Sendable {
    public var type: BlockType
    public var text: String
    public var rich: Data?
    public var indent: Int
    public var isChecked: Bool
    public var table: TableContent?

    public init(_ type: BlockType, _ text: String = "", indent: Int = 0, isChecked: Bool = false, rich: Data? = nil, table: TableContent? = nil) {
        self.type = type
        self.text = text
        self.indent = indent
        self.isChecked = isChecked
        self.rich = rich
        self.table = table
    }

    /// Whether a block of this type can go in a template.
    public static func keeps(_ type: BlockType) -> Bool {
        switch type {
        case .canvas, .image, .pdf, .pageLink, .databaseEmbed, .bookmark, .file, .audio, .meeting: false
        default: true
        }
    }
}
