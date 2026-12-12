import Foundation
import SwiftData
import JotfolkCore

// The first version of the Jotfolk data model.
//
// Rules imposed by CloudKit sync (applied here even before sync is turned on):
// - Every stored property has a default value or is optional.
// - No unique constraints: identity is our own `uuid`, used for links and de-duplication.
// - Every relationship is optional and has an inverse.
// - No ordered relationships: order lives in `sortKey` (see `FractionalIndex`).
// - Enums are stored as raw strings; complex settings as versioned JSON in `Data`.
// - Large files use external storage so CloudKit uploads them as assets.

public enum SchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    public static var models: [any PersistentModel.Type] {
        [
            Page.self,
            Block.self,
            PageCanvas.self,
            Database.self,
            PropertyDefinition.self,
            PropertyValue.self,
            ViewDefinition.self,
            Asset.self,
            PDFPageAnnotation.self,
        ]
    }

    // MARK: - Page

    /// Everything that opens is a page: a document, a database, or a database row.
    @Model
    public final class Page {
        public var uuid: UUID = UUID()
        public var title: String = ""
        /// The name of a Glyphfolk icon, or an emoji.
        public var icon: String?
        public var kindRaw: String = PageKind.document.rawValue
        /// Order among siblings. See `FractionalIndex`.
        public var sortKey: String = ""
        public var pageStyleRaw: String = PageStyle.sans.rawValue
        public var isFavorite: Bool = false
        public var isTemplate: Bool = false
        /// Plain text of all blocks, for search and Spotlight.
        public var plainTextCache: String = ""
        public var coverAssetUUID: UUID?
        public var createdAt: Date = Date()
        public var updatedAt: Date = Date()
        /// Set when the page (or one of its ancestors) was moved to the trash.
        public var trashedAt: Date?

        public var parent: Page?
        @Relationship(deleteRule: .cascade, inverse: \Page.parent)
        public var children: [Page]? = []

        @Relationship(deleteRule: .cascade, inverse: \Block.page)
        public var blocks: [Block]? = []

        /// The database this page hosts, when `kind == .database`.
        @Relationship(deleteRule: .cascade, inverse: \Database.hostPage)
        public var database: Database?

        /// The database this page is a row of, when `kind == .row`.
        @Relationship(deleteRule: .nullify, inverse: \Database.rows)
        public var rowOf: Database?

        @Relationship(deleteRule: .cascade, inverse: \PropertyValue.row)
        public var propertyValues: [PropertyValue]? = []

        public init(
            uuid: UUID = UUID(),
            title: String = "",
            icon: String? = nil,
            kind: PageKind = .document,
            sortKey: String = ""
        ) {
            self.uuid = uuid
            self.title = title
            self.icon = icon
            self.kindRaw = kind.rawValue
            self.sortKey = sortKey
        }
    }

    // MARK: - Block

    /// A piece of page content. Blocks form a flat list with indentation rather than a tree,
    /// which keeps ordering, editing and sync simple.
    @Model
    public final class Block {
        public var uuid: UUID = UUID()
        public var typeRaw: String = BlockType.paragraph.rawValue
        public var sortKey: String = ""
        /// Indentation level, 0...6.
        public var indent: Int = 0
        /// Encoded `AttributedString` (bold, italic, code, links, highlight).
        public var richText: Data = Data()
        /// Plain text of `richText`, for display fallbacks and search.
        public var plainText: String = ""
        public var isChecked: Bool = false
        public var isCollapsed: Bool = false
        /// Type-specific JSON settings (code language, callout icon, linked page, ...).
        public var payload: Data = Data()
        public var createdAt: Date = Date()
        public var updatedAt: Date = Date()

        public var page: Page?

        @Relationship(deleteRule: .cascade, inverse: \PageCanvas.block)
        public var canvas: PageCanvas?

        @Relationship(deleteRule: .nullify, inverse: \Asset.blocks)
        public var asset: Asset?

        public init(type: BlockType = .paragraph, plainText: String = "", sortKey: String = "", indent: Int = 0) {
            self.typeRaw = type.rawValue
            self.plainText = plainText
            self.sortKey = sortKey
            self.indent = indent
        }
    }

    // MARK: - Canvas

    /// A handwriting canvas inside a page (PencilKit drawing).
    @Model
    public final class PageCanvas {
        public var uuid: UUID = UUID()
        /// `PKDrawing.dataRepresentation()`.
        @Attribute(.externalStorage) public var drawing: Data = Data()
        /// Height in points; the width follows the page.
        public var height: Double = 320
        public var paperRaw: String = PaperStyle.dots.rawValue
        /// PNG preview for the Mac, widgets and search.
        @Attribute(.externalStorage) public var thumbnail: Data?
        /// Text recognized from the handwriting (later phase).
        public var recognizedText: String = ""
        public var updatedAt: Date = Date()

        public var block: Block?

        public init(height: Double = 320, paper: PaperStyle = .dots) {
            self.height = height
            self.paperRaw = paper.rawValue
        }
    }

    // MARK: - Database

    /// A collection of row pages with shared properties and several views.
    @Model
    public final class Database {
        public var uuid: UUID = UUID()
        public var createdAt: Date = Date()

        public var hostPage: Page?

        @Relationship(deleteRule: .cascade)
        public var rows: [Page]? = []

        @Relationship(deleteRule: .cascade, inverse: \PropertyDefinition.database)
        public var properties: [PropertyDefinition]? = []

        @Relationship(deleteRule: .cascade, inverse: \ViewDefinition.database)
        public var views: [ViewDefinition]? = []

        public init() {}
    }

    /// A column of a database. The row title is always `Page.title`.
    @Model
    public final class PropertyDefinition {
        public var uuid: UUID = UUID()
        public var name: String = ""
        public var typeRaw: String = PropertyType.text.rawValue
        public var sortKey: String = ""
        /// Versioned JSON: options with id/name/color, number format, relation target, ...
        public var config: Data = Data()

        public var database: Database?

        public init(name: String = "", type: PropertyType = .text, sortKey: String = "") {
            self.name = name
            self.typeRaw = type.rawValue
            self.sortKey = sortKey
        }
    }

    /// The value of one property for one row. Separate records (instead of one JSON blob per row)
    /// let two devices edit different properties of the same row without conflicts.
    @Model
    public final class PropertyValue {
        public var uuid: UUID = UUID()
        public var propertyUUID: UUID = UUID()
        public var text: String = ""
        public var number: Double?
        public var date: Date?
        public var dateEnd: Date?
        public var bool: Bool = false
        /// Selected option ids (select, status, multi-select).
        public var optionIDs: [String] = []
        /// Related row pages (relation).
        public var relatedPageUUIDs: [UUID] = []
        public var url: String = ""
        public var updatedAt: Date = Date()

        public var row: Page?

        public init(propertyUUID: UUID) {
            self.propertyUUID = propertyUUID
        }
    }

    /// A saved way of looking at a database: layout, filters, sorts and grouping.
    @Model
    public final class ViewDefinition {
        public var uuid: UUID = UUID()
        public var name: String = ""
        public var typeRaw: String = DatabaseViewType.table.rawValue
        public var sortKey: String = ""
        /// Versioned JSON: filters, sorts, group-by, date and cover properties, visible columns, widths.
        public var config: Data = Data()

        public var database: Database?

        public init(name: String = "", type: DatabaseViewType = .table, sortKey: String = "") {
            self.name = name
            self.typeRaw = type.rawValue
            self.sortKey = sortKey
        }
    }

    // MARK: - Files

    /// A stored file: an image or a PDF.
    @Model
    public final class Asset {
        public var uuid: UUID = UUID()
        public var kindRaw: String = AssetKind.image.rawValue
        public var filename: String = ""
        @Attribute(.externalStorage) public var data: Data = Data()
        public var pageCount: Int = 0
        @Attribute(.externalStorage) public var thumbnail: Data?
        public var createdAt: Date = Date()

        public var blocks: [Block]? = []

        @Relationship(deleteRule: .cascade, inverse: \PDFPageAnnotation.asset)
        public var annotations: [PDFPageAnnotation]? = []

        public init(kind: AssetKind = .image, filename: String = "") {
            self.kindRaw = kind.rawValue
            self.filename = filename
        }
    }

    /// Handwriting on one page of a PDF. The original PDF is never modified.
    @Model
    public final class PDFPageAnnotation {
        public var uuid: UUID = UUID()
        public var pageIndex: Int = 0
        @Attribute(.externalStorage) public var drawing: Data = Data()
        public var updatedAt: Date = Date()

        public var asset: Asset?

        public init(pageIndex: Int = 0) {
            self.pageIndex = pageIndex
        }
    }
}

// Current model types. Views and repositories use these names; migrations refer to the
// versioned ones.
public typealias Page = SchemaV1.Page
public typealias Block = SchemaV1.Block
public typealias PageCanvas = SchemaV1.PageCanvas
public typealias Database = SchemaV1.Database
public typealias PropertyDefinition = SchemaV1.PropertyDefinition
public typealias PropertyValue = SchemaV1.PropertyValue
public typealias ViewDefinition = SchemaV1.ViewDefinition
public typealias Asset = SchemaV1.Asset
public typealias PDFPageAnnotation = SchemaV1.PDFPageAnnotation

/// Migrations between schema versions. Only one version so far.
public enum JotfolkMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    public static var stages: [MigrationStage] { [] }
}
