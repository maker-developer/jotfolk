/// String-backed kinds stored in the data model.
///
/// SwiftData with CloudKit stores enums most safely as raw strings, so every model keeps a
/// `...Raw: String` field and exposes a typed accessor. Unknown values (for example, written
/// by a newer app version on another device) fall back to a safe default instead of failing.

/// What a page represents.
public enum PageKind: String, CaseIterable, Codable, Sendable {
    /// A regular document page with blocks.
    case document
    /// A page that hosts a database (its rows, properties and views).
    case database
    /// A row of a database: a page with property values and its own body.
    case row
}

/// The typography of a page.
public enum PageStyle: String, CaseIterable, Codable, Sendable {
    case sans
    case serif
    case mono
}

/// The type of a content block.
public enum BlockType: String, CaseIterable, Codable, Sendable {
    case paragraph
    case heading1
    case heading2
    case heading3
    case bulleted
    case numbered
    case todo
    case toggle
    case quote
    case callout
    case code
    case divider
    case canvas
    case image
    case pdf
    case pageLink
    case databaseEmbed
    /// A grid of text cells, like Notion's simple table. Its cells live in the payload.
    case table
    /// A math formula; its LaTeX source is the block's plain text.
    case equation
    /// A web link shown as a card with the page's title and image (YouTube plays inline).
    /// The URL and what was read from the page live in the payload.
    case bookmark
    /// Any attached file, kept as an asset.
    case file
    /// A voice recording, kept as an asset.
    case audio
    /// A list of the page's headings that jumps to each.
    case tableOfContents
    /// Puts the blocks indented under it side by side; `columnBreak` children start each
    /// new column. On narrow screens the columns stack.
    case columns
    case columnBreak
    /// A spreadsheet, like Excel or Numbers: sheets of cells with formulas. Its workbook
    /// lives in the payload. A page that holds only one is a spreadsheet page.
    case sheet
    /// How a document's paper is set up (`PaperSetup`), first in its page: with it, the page is a
    /// document like Word's, and the blocks after it are its paragraphs.
    case paper
    /// How a presentation is set up (`DeckSetup`), first in its page: the `.slide` blocks after it
    /// are its slides, in order.
    case deck
    case slide
    /// A meeting or a class: its recording is the block's file, and what was said (`Meeting`) lives in
    /// the payload.
    case meeting

    /// Whether the block holds editable text.
    public var hasText: Bool {
        switch self {
        case .divider, .canvas, .image, .pdf, .pageLink, .databaseEmbed, .table,
             .equation, .bookmark, .file, .audio, .tableOfContents, .columns, .columnBreak, .sheet, .paper, .deck, .slide, .meeting: false
        default: true
        }
    }
}

/// The type of a database property.
public enum PropertyType: String, CaseIterable, Codable, Sendable {
    case text
    case number
    case date
    case status
    case select
    case multiSelect
    case checkbox
    case relation
    case url
    /// People the row is about or assigned to: account ids, kept as the property's options so
    /// names and colours travel with the database.
    case person
    /// Worked out from the row's other properties.
    case formula
    /// A summary of a property of the rows a relation points to.
    case rollup
    case createdTime
    case editedTime
    /// A number each row gets once, in order (TASK-12).
    case uniqueID

    /// Worked out by the app, not written by the person.
    public var isComputed: Bool {
        switch self {
        case .formula, .rollup, .createdTime, .editedTime, .uniqueID: true
        default: false
        }
    }
}

/// The fixed groups every status option belongs to, so boards and widgets know what is done.
public enum StatusGroup: String, CaseIterable, Codable, Sendable {
    case toDo
    case inProgress
    case done
}

/// The layout of a database view.
public enum DatabaseViewType: String, CaseIterable, Codable, Sendable {
    case table
    case board
    case calendar
    case gallery
    case list
    case timeline
    case chart
    /// Questions that add a row when answered. Older builds show it as a table.
    case form
}

/// The paper drawn behind a handwriting canvas.
public enum PaperStyle: String, CaseIterable, Codable, Sendable {
    case blank
    case lined
    case grid
    case dots
}

/// The kind of a stored file.
public enum AssetKind: String, CaseIterable, Codable, Sendable {
    case image
    case pdf
    case file
    case audio
}
