import Foundation
import JotfolkCore

/// Writes a page as Markdown (to paste or keep anywhere) or as HTML (for the PDF).
///
/// Words the reader sees that aren't the person's own ("Handwriting", "Photo") come from the
/// app, so they're in the person's language.
public struct PageExporter {
    public struct Labels: Sendable {
        public var handwriting: String
        public var photo: String
        public var pdf: String
        public var database: String

        public init(handwriting: String, photo: String, pdf: String, database: String) {
            self.handwriting = handwriting
            self.photo = photo
            self.pdf = pdf
            self.database = database
        }

        public static let english = Labels(handwriting: "Handwriting", photo: "Photo", pdf: "PDF", database: "Database")
    }

    public let page: Page
    public var labels: Labels
    /// A picture for a block (a photo, or a canvas drawn as an image), with its MIME type.
    public var image: (Block) -> (data: Data, mime: String)?
    /// The title of a linked page.
    public var linkedTitle: (UUID) -> String?
    /// A database page's title and rows as a table, by page id.
    public var databaseTable: (UUID) -> (title: String, table: TableContent)?
    /// The page's cover: a photo, or one of the app's colors as a CSS background.
    public var cover: Cover?
    /// Where a block's picture or file goes, beside the page, for Markdown to point at it. Without
    /// it, or when it answers nothing, they're only named.
    public var attachment: ((Block) -> String?)?

    public enum Cover {
        case photo(data: Data, mime: String)
        case colors(css: String)
    }

    public init(
        page: Page,
        labels: Labels = .english,
        image: @escaping (Block) -> (data: Data, mime: String)? = { _ in nil },
        linkedTitle: @escaping (UUID) -> String? = { _ in nil },
        databaseTable: @escaping (UUID) -> (title: String, table: TableContent)? = { _ in nil },
        cover: Cover? = nil
    ) {
        self.cover = cover
        self.page = page
        self.labels = labels
        self.image = image
        self.linkedTitle = linkedTitle
        self.databaseTable = databaseTable
    }

    /// The kind of picture `data` holds, from its first bytes (JPEG when unsure).
    public static func mime(of data: Data) -> String {
        let head = [UInt8](data.prefix(12))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if head.starts(with: [0x47, 0x49, 0x46]) { return "image/gif" }
        if head.count >= 12, head[0...3] == [0x52, 0x49, 0x46, 0x46], head[8...11] == [0x57, 0x45, 0x42, 0x50] { return "image/webp" }
        return "image/jpeg"
    }

    private var title: String { page.title.isEmpty ? "Untitled" : page.title }

    /// A name for the exported file: the title without characters files can't have.
    public var filename: String {
        let cleaned = title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "-")
        return String(cleaned.prefix(80)).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Markdown

    public var markdown: String {
        var text = "# \(title)\n\n" + markdown(of: page.orderedBlocks)
        // A database page's own rows.
        if page.kind == .database, let database = databaseTable(page.uuid) {
            text += "\n" + database.table.markdown
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    /// Some of the page's blocks as Markdown, without the title (blocks copied together).
    public func markdown(of blocks: [Block]) -> String {
        let numbers = BlockEditing.listNumbers(blocks.map { BlockEditing.Shape($0.type, indent: $0.indent) })
        var lines: [String] = []
        var previousWasList = false
        for (index, block) in blocks.enumerated() {
            let pad = String(repeating: "  ", count: block.indent)
            let text = Self.markdownInline(block.plainText, rich: block.rich)
            let line: String
            var isList = false
            if [.canvas, .image, .pdf, .file, .audio, .meeting].contains(block.type), let path = attachment?(block) {
                let name = block.type == .canvas ? labels.handwriting : block.type == .image ? (text.isEmpty ? labels.photo : text) : block.asset?.filename ?? path
                let address = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
                if !lines.isEmpty, lines.last != "" { lines.append("") }
                lines.append("\(pad)\(block.type == .image || block.type == .canvas ? "!" : "")[\(name)](\(address))")
                previousWasList = false
                if block.type == .meeting, !block.meeting.lines.isEmpty { lines += ["", block.meeting.lines.map { "> [\(Meeting.clock($0.at))] \($0.text)" }.joined(separator: "\n>\n")] }
                continue
            }
            switch block.type {
            case .paragraph: line = pad + text
            case .heading1: line = "## \(text)"
            case .heading2: line = "### \(text)"
            case .heading3: line = "#### \(text)"
            case .bulleted, .toggle:
                line = "\(pad)- \(text)"; isList = true
            case .numbered:
                line = "\(pad)\(numbers[index] ?? 1). \(text)"; isList = true
            case .todo:
                var item = "\(pad)- [\(block.isChecked ? "x" : " ")] \(text)"
                if let due = block.dueDay { item += " (\(due.string))" }
                line = item; isList = true
            case .quote, .callout: line = "> " + text
            case .code: line = "```\(block.effectiveCodeLanguage.fenceName)\n\(block.plainText)\n```"
            case .divider: line = "---"
            case .table: line = block.table.markdown
            case .sheet: line = block.workbook.markdown()
            case .canvas: line = "*[\(labels.handwriting)]*"
            case .image: line = "*[\(labels.photo)]*"
            case .pdf: line = "*[\(labels.pdf): \(block.asset?.filename ?? "")]*"
            case .databaseEmbed:
                if let database = block.linkedPageID.flatMap(databaseTable) {
                    line = "**\(database.title)**\n\n" + database.table.markdown
                } else {
                    line = "*[\(labels.database)]*"
                }
            case .pageLink:
                let name = block.linkedPageID.flatMap(linkedTitle) ?? "—"
                line = "\(pad)→ \(name)"
            case .equation: line = "$$\n\(block.plainText)\n$$"
            case .bookmark:
                let bookmark = block.bookmark
                line = "\(pad)[\(bookmark?.title ?? bookmark?.host ?? "")](\(bookmark?.url ?? ""))"
            case .file, .audio: line = "\(pad)📎 \(block.asset?.filename ?? "")"
            case .tableOfContents:
                line = Self.headings(of: page).map { String(repeating: "  ", count: $0.level - 1) + "- " + $0.text }.joined(separator: "\n")
                isList = true
            case .slide: line = block.slide.markdown
            case .meeting:
                guard !block.meeting.lines.isEmpty else { continue }
                line = block.meeting.lines.map { "> [\(Meeting.clock($0.at))] \($0.text)" }.joined(separator: "\n>\n")
            case .columns, .columnBreak, .paper, .deck: continue
            }
            // List items stay together; everything else gets a blank line around it.
            if !(isList && previousWasList), !lines.isEmpty, lines.last != "" { lines.append("") }
            lines.append(line)
            previousWasList = isList
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    static func markdownInline(_ text: String, rich: RichText) -> String {
        rich.segments(of: text).map { piece in
            var out = piece.text
            // Marks around the words, not the spaces at their edges.
            let leading = String(out.prefix { $0 == " " })
            let trailing = String(out.reversed().prefix { $0 == " " })
            let core = out.trimmingCharacters(in: .whitespaces)
            guard !core.isEmpty, !piece.marks.isEmpty else { return out }
            out = core
            if piece.marks.contains(.highlight) { out = "==\(out)==" }
            if piece.marks.contains(.strikethrough) { out = "~~\(out)~~" }
            if piece.marks.contains(.italic) { out = "*\(out)*" }
            if piece.marks.contains(.bold) { out = "**\(out)**" }
            return leading + out + trailing
        }.joined()
    }

    // MARK: - HTML

    /// The page as a piece of HTML (its title, blocks and, for a database, its rows), without
    /// the document around it: for the PDF, and for the page published to the web.
    public var bodyHTML: String {
        let blocks = page.orderedBlocks
        let numbers = BlockEditing.listNumbers(blocks.map { BlockEditing.Shape($0.type, indent: $0.indent) })
        var body = ""
        // The cover across the top, as on the page. Styled in place, so it shows the same on the
        // web and in the PDF whatever their style sheets say.
        let frame = "margin:0 0 32px;height:clamp(180px,38vw,300px);border-radius:14px;overflow:hidden;background:#F1EFEA"
        switch cover {
        case .photo(let data, let mime):
            body += "<figure class=\"cover\" style=\"\(frame)\"><img src=\"data:\(mime);base64,\(data.base64EncodedString())\" alt=\"\" style=\"display:block;width:100%;height:100%;object-fit:cover;border-radius:0\"></figure>\n"
        case .colors(let css):
            body += "<figure class=\"cover\" style=\"\(frame);background:\(Self.escape(css))\"></figure>\n"
        case nil:
            break
        }
        body += "<h1 class=\"title\">\(Self.escape(title))</h1>\n"
        for (index, block) in blocks.enumerated() {
            let text = Self.htmlInline(block.plainText, rich: block.rich)
            // On paper, a paragraph can be centered or at the right, and be a title that isn't the page's.
            let look = block.paragraphLook, placed = look.align.map { "text-align:\($0.rawValue);" } ?? ""
            let indent = block.indent > 0 || !placed.isEmpty ? " style=\"\(block.indent > 0 ? "margin-left:\(block.indent * 22)px;" : "")\(placed)\"" : ""
            switch block.type {
            case .paragraph where look.role == .title: body += "<h1\(indent)>\(text)</h1>\n"
            case .paragraph where look.role == .subtitle || look.role == .caption: body += "<p class=\"note\"\(indent)>\(text)</p>\n"
            case .paragraph:
                body += text.isEmpty ? "" : "<p\(indent)>\(text)</p>\n"
            case .heading1: body += "<h2\(indent)>\(text)</h2>\n"
            case .heading2: body += "<h3\(indent)>\(text)</h3>\n"
            case .heading3: body += "<h4\(indent)>\(text)</h4>\n"
            case .bulleted, .toggle:
                body += "<p class=\"item\"\(indent)><span class=\"marker\">\(block.indent % 2 == 0 ? "•" : "◦")</span>\(text)</p>\n"
            case .numbered:
                body += "<p class=\"item\"\(indent)><span class=\"marker\">\(numbers[index] ?? 1).</span>\(text)</p>\n"
            case .todo:
                let box = block.isChecked ? "☑" : "☐"
                let due = block.dueDay.map { " <span class=\"due\">\($0.string)</span>" } ?? ""
                let words = block.isChecked ? "<s>\(text)</s>" : text
                body += "<p class=\"item\"\(indent)><span class=\"marker\">\(box)</span>\(words)\(due)</p>\n"
            case .quote: body += "<blockquote>\(text)</blockquote>\n"
            case .callout: body += "<div class=\"callout\">\(text)</div>\n"
            case .code: body += "<pre>\(Self.escape(block.plainText))</pre>\n"
            case .divider: body += "<hr>\n"
            case .table: body += Self.tableHTML(block.table)
            case .sheet: body += Self.sheetHTML(block.workbook)
            case .image, .canvas:
                if let picture = image(block) {
                    body += "<p><img src=\"data:\(picture.mime);base64,\(picture.data.base64EncodedString())\"></p>\n"
                } else {
                    body += "<p class=\"note\">[\(Self.escape(block.type == .canvas ? labels.handwriting : labels.photo))]</p>\n"
                }
            case .pdf: body += "<p class=\"note\">[\(Self.escape(labels.pdf)): \(Self.escape(block.asset?.filename ?? ""))]</p>\n"
            case .databaseEmbed:
                if let database = block.linkedPageID.flatMap(databaseTable) {
                    body += "<h3>\(Self.escape(database.title))</h3>\n" + Self.tableHTML(database.table)
                } else {
                    body += "<p class=\"note\">[\(Self.escape(labels.database))]</p>\n"
                }
            case .pageLink:
                let name = block.linkedPageID.flatMap(linkedTitle) ?? "—"
                body += "<p class=\"link\"\(indent)>→ \(Self.escape(name))</p>\n"
            case .equation:
                if let picture = image(block) {
                    body += "<p class=\"equation\"><img src=\"data:\(picture.mime);base64,\(picture.data.base64EncodedString())\" style=\"max-height:\(Self.equationHeight(picture.data))px\"></p>\n"
                } else {
                    body += "<pre>\(Self.escape(block.plainText))</pre>\n"
                }
            case .bookmark:
                let bookmark = block.bookmark
                let title = Self.escape(bookmark?.title ?? bookmark?.host ?? "")
                let url = Self.escape(bookmark?.url ?? "")
                let link = Self.isWebLink(bookmark?.url) ? "<a href=\"\(url)\">\(title)</a>" : title
                body += "<div class=\"bookmark\">\(link)<br><span class=\"note\">\(url)</span></div>\n"
            case .file, .audio:
                body += "<p class=\"note\"\(indent)>📎 \(Self.escape(block.asset?.filename ?? ""))</p>\n"
            case .tableOfContents:
                for heading in Self.headings(of: page) {
                    body += "<p class=\"toc\" style=\"margin-left:\((heading.level - 1) * 18)px\">\(Self.escape(heading.text))</p>\n"
                }
            case .slide:
                // As it looks, with its words for whoever can't see it and for searching.
                if block.slide.isHidden { continue }
                if let picture = image(block) {
                    body += "<p><img src=\"data:\(picture.mime);base64,\(picture.data.base64EncodedString())\" alt=\"\(Self.escape(block.slide.items.map(\.text).filter { !$0.isEmpty }.joined(separator: ". ")))\" style=\"width:100%\"></p>\n"
                } else { body += Self.slideHTML(block.slide) }
            // What was said stays with the person: this goes out to others, and only the notes do.
            case .meeting: break
            case .columns, .columnBreak, .paper, .deck: break
            }
        }
        if page.kind == .database, let database = databaseTable(page.uuid) { body += Self.tableHTML(database.table) }
        return body
    }

    public var html: String {
        """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><style>
        * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
        body { font-family: -apple-system, "Helvetica Neue", sans-serif; font-size: 12pt; line-height: 1.5; color: #0E0E0C; }
        h1.title { font-size: 24pt; margin: 0 0 14pt; }
        h2 { font-size: 17pt; margin: 16pt 0 6pt; } h3 { font-size: 14pt; margin: 14pt 0 4pt; } h4 { font-size: 12.5pt; margin: 12pt 0 4pt; }
        p { margin: 0 0 7pt; } p.item { margin: 0 0 3pt; } .marker { color: #737373; display: inline-block; min-width: 18px; }
        .due { color: #737373; font-size: 10pt; } .note, .link { color: #737373; }
        blockquote { border-left: 2px solid #3A3A3A; margin: 6pt 0; padding-left: 10pt; }
        .callout { background: #F3F1EC; border-radius: 8px; padding: 8pt 10pt; margin: 6pt 0; }
        pre { background: #F3F1EC; border-radius: 8px; padding: 8pt 10pt; font-family: Menlo, monospace; font-size: 10pt; white-space: pre-wrap; }
        hr { border: none; border-top: 1px solid #E4E1D9; margin: 12pt 0; }
        table { border-collapse: collapse; margin: 6pt 0 10pt; } td, th { border: 1px solid #E4E1D9; padding: 4pt 8pt; text-align: left; vertical-align: top; }
        th { background: #F3F1EC; } img { max-width: 100%; border-radius: 6px; }
        mark { background: #F6E36B; }
        .equation { text-align: center; } .equation img { border-radius: 0; }
        .bookmark { border: 1px solid #E4E1DA; border-radius: 8px; padding: 10px 12px; margin: 10px 0; }
        .bookmark a { color: #37352F; font-weight: 600; text-decoration: none; }
        .toc { color: #6B6862; margin: 3px 0; }
        </style></head><body>
        \(bodyHTML)</body></html>
        """
    }

    /// The page's headings with their level (1–3), for a table of contents.
    public static func headings(of page: Page) -> [(id: UUID, level: Int, text: String)] {
        page.orderedBlocks.compactMap { block in
            let level: Int
            switch block.type {
            case .heading1: level = 1
            case .heading2: level = 2
            case .heading3: level = 3
            default: return nil
            }
            let text = block.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : (block.uuid, level, text)
        }
    }

    /// Equation images are drawn at 3×; show them at their natural size.
    static func equationHeight(_ png: Data) -> Int {
        // PNG height lives in bytes 20–23 of the IHDR chunk.
        guard png.count > 24 else { return 60 }
        let bytes = [UInt8](png[20..<24])
        let height = bytes.reduce(0) { $0 << 8 | Int($1) }
        return max(16, height / 3)
    }

    static func htmlInline(_ text: String, rich: RichText) -> String {
        rich.segments(of: text).map { piece in
            var out = escape(piece.text).replacingOccurrences(of: "\n", with: "<br>")
            if piece.marks.contains(.highlight) { out = "<mark>\(out)</mark>" }
            if piece.marks.contains(.strikethrough) { out = "<s>\(out)</s>" }
            if piece.marks.contains(.italic) { out = "<em>\(out)</em>" }
            if piece.marks.contains(.bold) { out = "<strong>\(out)</strong>" }
            if piece.marks.contains(.underline) { out = "<u>\(out)</u>" }
            if piece.marks.contains(.superscript) { out = "<sup>\(out)</sup>" }
            if piece.marks.contains(.subscript) { out = "<sub>\(out)</sub>" }
            var style: [String] = []
            if let size = piece.marks.size { style.append("font-size: \(size)pt") }
            if let face = piece.marks.face { style.append("font-family: '\(face.name)', \(face.isSerif ? "serif" : "sans-serif")") }
            if let color = piece.marks.color { style.append("color: #\(Self.inkHex[color] ?? "37352F")") }
            if let background = piece.marks.background { style.append("background: #\(Self.fillHex[background] ?? "ECEAE6")") }
            if !style.isEmpty { out = "<span style=\"\(style.joined(separator: "; "))\">\(out)</span>" }
            return out
        }.joined()
    }

    /// The light-mode colours of text and backgrounds, as on the page.
    static let inkHex: [OptionColor: String] = [
        .gray: "7A766E", .brown: "6E4E39", .orange: "8A4A15", .yellow: "9A7A0C", .green: "2C6A3B",
        .blue: "24519E", .purple: "5F3A8E", .pink: "8E2F5E", .red: "9A302A",
    ]
    static let fillHex: [OptionColor: String] = [
        .gray: "ECEAE6", .brown: "F0E5DC", .orange: "FBE3CF", .yellow: "F8EDC3", .green: "DCEEDF",
        .blue: "DCE7FA", .purple: "EADFF7", .pink: "F8DDEA", .red: "F9DCD8",
    ]

    static func tableHTML(_ table: TableContent) -> String {
        var html = "<table>\n"
        for row in 0..<table.rowCount {
            html += "<tr>"
            for column in 0..<table.columnCount {
                let isHeader = (table.hasHeaderRow && row == 0) || (table.hasHeaderColumn && column == 0)
                let tag = isHeader ? "th" : "td"
                html += "<\(tag)>\(escape(table[row, column]).replacingOccurrences(of: "\n", with: "<br>"))</\(tag)>"
            }
            html += "</tr>\n"
        }
        return html + "</table>\n"
    }

    /// A spreadsheet as one table per sheet, with its values worked out.
    static func sheetHTML(_ workbook: Workbook) -> String {
        var html = ""
        for index in workbook.sheets.indices {
            let rows = workbook.shownValues(sheet: index)
            if workbook.sheets.count > 1 { html += "<h3>\(escape(workbook.sheets[index].name))</h3>\n" }
            guard !rows.isEmpty else { continue }
            html += "<table>\n"
            for row in rows {
                html += "<tr>" + row.map { "<td>\(escape($0))</td>" }.joined() + "</tr>\n"
            }
            html += "</table>\n"
        }
        return html
    }

    /// A slide's words, for whoever reads the presentation without its look.
    static func slideHTML(_ slide: Slide) -> String {
        var html = "<hr>\n"
        for item in slide.items {
            if let table = item.table { html += tableHTML(table); continue }
            for paragraph in item.paragraphs where !paragraph.text.isEmpty {
                let text = htmlInline(paragraph.text, rich: paragraph.rich)
                html += item.role == .title ? "<h3>\(text)</h3>\n" : paragraph.marker == .none ? "<p>\(text)</p>\n"
                    : "<p class=\"item\" style=\"margin-left:\(paragraph.level * 22)px\"><span class=\"marker\">•</span>\(text)</p>\n"
            }
        }
        return html
    }

    /// Only web links become links: never `javascript:` or other schemes.
    static func isWebLink(_ text: String?) -> Bool {
        guard let text, let scheme = URL(string: text)?.scheme?.lowercased() else { return false }
        return scheme == "https" || scheme == "http"
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
