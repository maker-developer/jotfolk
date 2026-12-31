import Foundation

/// Reads a Notion export ("Markdown & CSV", as a ZIP or an unzipped folder) into a plan of
/// pages, blocks and databases that the app then creates.
///
/// What it keeps:
/// - The page tree: every page under its parent, in the order the parent shows them.
/// - Text with its headings, lists, to-dos, quotes, callouts, code, equations, tables,
///   dividers, bold, italics, strikethrough and highlights.
/// - Images, PDFs and other attached files, read from the export.
/// - Links between pages: a subpage or a linked page stays a link in its place, and an inline
///   or full-page database appears where it was.
/// - Databases: their columns with a type guessed from the values (number, date, checkbox,
///   URL, select, multi-select, status or text) and each row with its own page content.
///
/// The export has no page icons or database views; those are not invented.
public enum NotionImport {
    // MARK: - Plan

    public struct Plan: Sendable {
        /// Pages with no parent in the export, in title order.
        public var roots: [Page]
        public var pageCount: Int
        public var databaseCount: Int
        public var rowCount: Int
        public var fileCount: Int
        /// Images and files a page points to that the export doesn't contain.
        public var missingFiles: Int

        public var isEmpty: Bool { roots.isEmpty }
    }

    public struct Page: Sendable, Identifiable {
        public var id: UUID
        public var title: String
        public var blocks: [Block]
        public var children: [Page]
        /// Set when the page is a database.
        public var database: Database?
    }

    public struct Database: Sendable {
        /// Columns other than the title, in the export's order.
        public var columns: [Column]
        public var rows: [Row]
        /// What the title column is called ("Name", "Nombre"…).
        public var titleName: String
    }

    public struct Column: Sendable, Equatable {
        public var name: String
        public var type: PropertyType
        /// Choices of a select, multi-select or status column, in the order they first appear.
        public var options: [String]
        /// For a date column: how its values are written, to read them back.
        public var dateFormat: String?
    }

    public struct Row: Sendable, Identifiable {
        public var id: UUID
        public var title: String
        /// One raw value per column, cleaned of Notion's link paths.
        public var cells: [String]
        public var blocks: [Block]
        public var children: [Page]
    }

    public struct Block: Sendable, Equatable {
        public var type: BlockType
        public var text: String
        public var rich: RichText
        public var indent: Int
        public var isChecked: Bool
        /// The page or database a `.pageLink` or `.databaseEmbed` block points to.
        public var target: UUID?
        /// Path in the export of the image, PDF or file an `.image`, `.pdf` or `.file` block shows.
        public var file: String?
        /// The web address of a `.bookmark`.
        public var url: String?
        public var table: TableContent?

        init(_ type: BlockType, text: String = "", rich: RichText = .empty, indent: Int = 0, isChecked: Bool = false,
             target: UUID? = nil, file: String? = nil, url: String? = nil, table: TableContent? = nil) {
            self.type = type
            self.text = text
            self.rich = rich
            self.indent = indent
            self.isChecked = isChecked
            self.target = target
            self.file = file
            self.url = url
            self.table = table
        }
    }

    /// The files of an export: a ZIP's entries or a folder's files, by path with "/".
    public protocol Files: Sendable {
        var paths: [String] { get }
        func data(at path: String) throws -> Data
    }

    public enum Failure: Error, Equatable, Sendable {
        /// No Markdown or CSV file from Notion in it.
        case nothingToImport
    }

    // MARK: - Reading

    public static func plan(from files: any Files) throws -> Plan {
        var reader = Reader(files: files)
        return try reader.read()
    }

    /// Notion's file and folder names end with the page's 32-character id: "Notes 1a2b…f.md".
    /// The name without it (and without a database's "_all").
    public static func cleanName(_ name: String) -> String {
        var base = name
        if let dot = base.lastIndex(of: "."), ["md", "csv"].contains(base[base.index(after: dot)...].lowercased()) {
            base = String(base[..<dot])
        }
        if base.hasSuffix("_all") { base = String(base.dropLast(4)) }
        let parts = base.split(separator: " ")
        if let last = parts.last, last.count == 32, last.allSatisfy(\.isHexDigit) {
            base = parts.dropLast().joined(separator: " ")
        }
        return base.trimmingCharacters(in: .whitespaces)
    }

    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tif", "tiff", "bmp"]

    // MARK: - Reader

    enum Target {
        case page(UUID)
        case database(UUID)
        case file(String)
        case web(String)
        case missing
    }

    /// One Markdown page or CSV database of the export.
    struct Item {
        var id = UUID()
        var path: String
        /// The path without its extension: where its subpages' folder would be.
        var key: String
        var directory: String
        var isDatabase: Bool
        var title: String
        var text = ""
        var parent: Int?
        var children: [Int] = []
        /// For a database: its rows, by item index.
        var rows: [Int] = []
        var isRow = false
    }

    struct Reader {
        let files: any Files
        var items: [Item] = []
        var byPath: [String: Int] = [:]
        var byKey: [String: Int] = [:]
        var byCleanKey: [String: Int] = [:]
        var allPaths: Set<String> = []
        var fileCount = 0
        var missingFiles = 0
        var countedFiles: Set<String> = []

        init(files: any Files) {
            self.files = files
        }

        mutating func read() throws -> Plan {
            let paths = files.paths.filter(Self.isContent)
            allPaths = Set(paths)

            // Databases: prefer "Name _all.csv" (every row) over "Name.csv" (the view's rows).
            var csvByKey: [String: String] = [:]
            for path in paths where path.lowercased().hasSuffix(".csv") {
                let stem = String(path.dropLast(4))
                let key = stem.hasSuffix("_all") ? String(stem.dropLast(4)) : stem
                if csvByKey[key] == nil || stem.hasSuffix("_all") { csvByKey[key] = path }
            }
            for (key, path) in csvByKey.sorted(by: { $0.key < $1.key }) {
                add(Item(path: path, key: key, directory: Self.directory(of: path), isDatabase: true, title: NotionImport.cleanName(Self.name(of: path))))
            }
            for path in paths.sorted() where path.lowercased().hasSuffix(".md") {
                add(Item(path: path, key: String(path.dropLast(3)), directory: Self.directory(of: path), isDatabase: false, title: NotionImport.cleanName(Self.name(of: path))))
            }
            guard !items.isEmpty else { throw Failure.nothingToImport }

            // Page text and titles.
            for index in items.indices where !items[index].isDatabase {
                let text = (try? files.data(at: items[index].path)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                items[index].text = text
                if let title = Self.heading(of: text) { items[index].title = title }
            }

            // Who is under whom: the item whose folder holds this one.
            for index in items.indices {
                guard let parent = owner(of: items[index].directory) else { continue }
                items[index].parent = parent
                if items[parent].isDatabase && !items[index].isDatabase {
                    items[index].isRow = true
                    items[parent].rows.append(index)
                } else {
                    items[parent].children.append(index)
                }
            }

            var pageCount = 0
            var databaseCount = 0
            var rowCount = 0
            let roots = items.indices
                .filter { items[$0].parent == nil }
                .sorted { items[$0].title.localizedStandardCompare(items[$1].title) == .orderedAscending }
            var built: [Page] = []
            for root in roots {
                built.append(buildPage(root, pages: &pageCount, databases: &databaseCount, rows: &rowCount))
            }
            return Plan(roots: built, pageCount: pageCount, databaseCount: databaseCount, rowCount: rowCount, fileCount: fileCount, missingFiles: missingFiles)
        }

        private mutating func add(_ item: Item) {
            let index = items.count
            items.append(item)
            byPath[item.path] = index
            byKey[item.key] = index
            byCleanKey[Self.cleanKey(item.key)] = index
        }

        /// The page or database whose folder is `directory`, or the nearest one above it.
        /// Folders without a page of their own ("Private & Shared") are passed through.
        private func owner(of directory: String) -> Int? {
            var folder = directory
            while !folder.isEmpty {
                if let index = byKey[folder] ?? byCleanKey[Self.cleanKey(folder)] { return index }
                folder = Self.directory(of: folder)
            }
            return nil
        }

        // MARK: Building

        private mutating func buildPage(_ index: Int, pages: inout Int, databases: inout Int, rows: inout Int) -> Page {
            let item = items[index]
            if item.isDatabase {
                databases += 1
                return Page(id: item.id, title: item.title, blocks: [], children: buildChildren(index, pages: &pages, databases: &databases, rows: &rows, order: []),
                            database: buildDatabase(index, pages: &pages, databases: &databases, rows: &rows))
            }
            pages += 1
            let (blocks, order) = parseBody(item.text, of: index, skipping: [])
            let children = buildChildren(index, pages: &pages, databases: &databases, rows: &rows, order: order)
            return Page(id: item.id, title: item.title, blocks: blocks, children: children, database: nil)
        }

        /// Subpages in the order the page links them, then the rest by title.
        private mutating func buildChildren(_ index: Int, pages: inout Int, databases: inout Int, rows: inout Int, order: [UUID]) -> [Page] {
            let children = items[index].children
            let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            let sorted = children.sorted { a, b in
                let ra = rank[items[a].id] ?? Int.max
                let rb = rank[items[b].id] ?? Int.max
                if ra != rb { return ra < rb }
                return items[a].title.localizedStandardCompare(items[b].title) == .orderedAscending
            }
            var result: [Page] = []
            for child in sorted {
                result.append(buildPage(child, pages: &pages, databases: &databases, rows: &rows))
            }
            return result
        }

        private mutating func buildDatabase(_ index: Int, pages: inout Int, databases: inout Int, rows: inout Int) -> Database {
            let item = items[index]
            let text = (try? files.data(at: item.path)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let table = CSVTable(text: text)
            let titleName = table.header.first ?? "Name"
            let columnNames = Array(table.header.dropFirst())
            let cleanedRows = table.rows.map { $0.map(Self.cleanCell) }
            var columns: [Column] = []
            for (offset, name) in columnNames.enumerated() {
                columns.append(ColumnGuess.column(named: name, values: cleanedRows.map { $0[offset + 1] }))
            }

            // Each CSV row gets the Markdown page Notion wrote for it, matched by title.
            var pagesByTitle: [String: [Int]] = [:]
            for rowIndex in item.rows {
                pagesByTitle[items[rowIndex].title, default: []].append(rowIndex)
            }
            var result: [Row] = []
            for cells in cleanedRows {
                let title = cells.first ?? ""
                var row = Row(id: UUID(), title: title, cells: Array(cells.dropFirst()), blocks: [], children: [])
                if var matches = pagesByTitle[title], !matches.isEmpty {
                    let pageIndex = matches.removeFirst()
                    pagesByTitle[title] = matches
                    row.id = items[pageIndex].id
                    row.blocks = parseBody(items[pageIndex].text, of: pageIndex, skipping: Set(table.header)).blocks
                    row.children = buildChildren(pageIndex, pages: &pages, databases: &databases, rows: &rows, order: [])
                }
                result.append(row)
            }
            // Row pages with no line in the CSV still come in, with an empty row.
            for leftovers in pagesByTitle.values {
                for pageIndex in leftovers {
                    result.append(Row(
                        id: items[pageIndex].id, title: items[pageIndex].title,
                        cells: Array(repeating: "", count: columns.count),
                        blocks: parseBody(items[pageIndex].text, of: pageIndex, skipping: Set(table.header)).blocks,
                        children: buildChildren(pageIndex, pages: &pages, databases: &databases, rows: &rows, order: [])
                    ))
                }
            }
            rows += result.count
            return Database(columns: columns, rows: result, titleName: titleName)
        }

        // MARK: Page text

        /// The blocks of a page's Markdown, and the pages it links in the order they appear.
        /// `skipping` names a row's properties, which Notion writes as "Name: value" lines
        /// under the title.
        private mutating func parseBody(_ text: String, of index: Int, skipping properties: Set<String>) -> (blocks: [Block], order: [UUID]) {
            let directory = items[index].directory
            var lines = text.components(separatedBy: .newlines)
            // The title line.
            if let first = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
               lines[first].trimmingCharacters(in: .whitespaces).hasPrefix("# ") {
                lines.removeSubrange(0...first)
            }
            // A row's properties, up to the first empty line.
            if !properties.isEmpty {
                var position = 0
                while position < lines.count, lines[position].trimmingCharacters(in: .whitespaces).isEmpty { position += 1 }
                var end = position
                while end < lines.count, let colon = lines[end].range(of: ": "),
                      properties.contains(String(lines[end][..<colon.lowerBound])) {
                    end += 1
                }
                if end > position { lines.removeSubrange(0..<end) }
            }

            var blocks: [Block] = []
            var order: [UUID] = []
            var code: [String]?
            var equation: [String]?
            var aside: [String]?
            var table: [String] = []
            var paragraph: [String] = []
            var paragraphIndent = 0

            func flushParagraph() {
                guard !paragraph.isEmpty else { return }
                let (clean, rich) = MarkdownBlocks.inline(paragraph.joined(separator: "\n"))
                if !clean.isEmpty { blocks.append(Block(.paragraph, text: clean, rich: rich, indent: paragraphIndent)) }
                paragraph = []
            }
            func flushTable() {
                guard !table.isEmpty else { return }
                let joined = table.joined(separator: "\n")
                if let content = TableContent(markdown: joined.replacingOccurrences(of: "<br>", with: " ")) {
                    blocks.append(Block(.table, text: content.plainText, table: content))
                } else {
                    blocks.append(Block(.paragraph, text: joined))
                }
                table = []
            }

            for raw in lines {
                let trimmed = raw.trimmingCharacters(in: .whitespaces)
                if var open = code {
                    if trimmed.hasPrefix("```") {
                        blocks.append(Block(.code, text: open.joined(separator: "\n")))
                        code = nil
                    } else {
                        open.append(raw)
                        code = open
                    }
                    continue
                }
                if var open = equation {
                    if trimmed == "$$" {
                        blocks.append(Block(.equation, text: open.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)))
                        equation = nil
                    } else {
                        open.append(raw)
                        equation = open
                    }
                    continue
                }
                if var open = aside {
                    if trimmed.hasPrefix("</aside>") {
                        let body = open.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
                        let (clean, rich) = MarkdownBlocks.inline(Self.withoutImageTags(body))
                        if !clean.isEmpty { blocks.append(Block(.callout, text: clean, rich: rich)) }
                        aside = nil
                    } else {
                        open.append(raw)
                        aside = open
                    }
                    continue
                }

                if trimmed.hasPrefix("|") {
                    flushParagraph()
                    table.append(trimmed)
                    continue
                }
                flushTable()

                if trimmed.isEmpty {
                    flushParagraph()
                    continue
                }
                if trimmed.hasPrefix("```") {
                    flushParagraph()
                    code = []
                    continue
                }
                if trimmed == "$$" {
                    flushParagraph()
                    equation = []
                    continue
                }
                if trimmed.count > 4, trimmed.hasPrefix("$$"), trimmed.hasSuffix("$$") {
                    flushParagraph()
                    blocks.append(Block(.equation, text: String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)))
                    continue
                }
                if trimmed.hasPrefix("<aside") {
                    flushParagraph()
                    let rest = trimmed.firstIndex(of: ">").map { String(trimmed[trimmed.index(after: $0)...]) } ?? ""
                    aside = rest.isEmpty ? [] : [rest]
                    continue
                }
                if ["---", "***", "___"].contains(trimmed) {
                    flushParagraph()
                    blocks.append(Block(.divider))
                    continue
                }

                let indent = min(Self.indent(of: raw), BlockEditing.maxIndent)

                // A link on a line of its own: a subpage, a database, a picture, a file or a
                // web page.
                if let link = Self.wholeLineLink(trimmed) {
                    flushParagraph()
                    switch resolve(link.href, from: directory) {
                    case .page(let id):
                        blocks.append(Block(.pageLink, indent: indent, target: id))
                        order.append(id)
                        continue
                    case .database(let id):
                        blocks.append(Block(.databaseEmbed, indent: indent, target: id))
                        order.append(id)
                        continue
                    case .file(let path):
                        let ext = (path as NSString).pathExtension.lowercased()
                        let type: BlockType = NotionImport.imageExtensions.contains(ext) ? .image : ext == "pdf" ? .pdf : .file
                        if !countedFiles.contains(path) {
                            countedFiles.insert(path)
                            fileCount += 1
                        }
                        blocks.append(Block(type, text: link.isImage ? "" : link.label, indent: indent, file: path))
                        continue
                    case .web(let url):
                        blocks.append(Block(.bookmark, indent: indent, url: url))
                        continue
                    case .missing:
                        if link.isImage || Self.isFileLike(link.href) {
                            missingFiles += 1
                            if link.isImage { continue }
                        }
                        let (clean, rich) = MarkdownBlocks.inline(link.label)
                        if !clean.isEmpty { blocks.append(Block(.paragraph, text: clean, rich: rich, indent: indent)) }
                        continue
                    }
                }
                if (trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://")), !trimmed.contains(" ") {
                    flushParagraph()
                    blocks.append(Block(.bookmark, indent: indent, url: trimmed))
                    continue
                }

                let line = trimmed.replacingOccurrences(of: "<br>", with: "\n")
                guard let parsed = MarkdownBlocks.line(line, exactHeadings: true) else { continue }
                if parsed.type == .paragraph {
                    // Lines that follow each other with no empty line between are one block
                    // with line breaks, as Notion writes them.
                    if paragraph.isEmpty { paragraphIndent = indent }
                    paragraph.append(line)
                    continue
                }
                flushParagraph()
                blocks.append(Block(
                    parsed.type, text: parsed.text, rich: parsed.rich,
                    indent: parsed.type == .heading1 || parsed.type == .heading2 || parsed.type == .heading3 ? 0 : indent,
                    isChecked: parsed.isChecked
                ))
            }
            if let open = code { blocks.append(Block(.code, text: open.joined(separator: "\n"))) }
            if let open = equation { blocks.append(Block(.equation, text: open.joined(separator: "\n"))) }
            flushParagraph()
            flushTable()
            return (blocks, order)
        }

        /// Where a link in a page goes.
        private func resolve(_ href: String, from directory: String) -> Target {
            let address = href.trimmingCharacters(in: .whitespaces)
            if address.contains("://") || address.hasPrefix("mailto:") {
                return address.hasPrefix("http") ? .web(address) : .missing
            }
            let decoded = address.removingPercentEncoding ?? address
            let path = Self.normalize(directory.isEmpty ? decoded : directory + "/" + decoded)
            if let index = byPath[path] ?? byPath[Self.allVariant(of: path)] {
                return items[index].isDatabase ? .database(items[index].id) : .page(items[index].id)
            }
            let lower = path.lowercased()
            if lower.hasSuffix(".md") || lower.hasSuffix(".csv") {
                let key = lower.hasSuffix(".md") ? String(path.dropLast(3)) : String(path.dropLast(4))
                if let index = byCleanKey[Self.cleanKey(key)] {
                    return items[index].isDatabase ? .database(items[index].id) : .page(items[index].id)
                }
                return .missing
            }
            return allPaths.contains(path) ? .file(path) : .missing
        }

        // MARK: Helpers

        static func isContent(_ path: String) -> Bool {
            let name = Self.name(of: path)
            return !path.hasSuffix("/") && !path.hasPrefix("__MACOSX/") && !name.hasPrefix("._") && name != ".DS_Store"
        }

        static func name(of path: String) -> String {
            path.split(separator: "/").last.map(String.init) ?? path
        }

        static func directory(of path: String) -> String {
            guard let slash = path.lastIndex(of: "/") else { return "" }
            return String(path[..<slash])
        }

        /// A key with every folder's and file's Notion id taken off, to match exports whose
        /// folders and files are named slightly differently.
        static func cleanKey(_ key: String) -> String {
            key.split(separator: "/").map { NotionImport.cleanName(String($0) + ".md").lowercased() }.joined(separator: "/")
        }

        static func allVariant(of path: String) -> String {
            path.lowercased().hasSuffix(".csv") ? String(path.dropLast(4)) + "_all.csv" : path
        }

        /// Resolves "." and ".." in a path inside the export.
        static func normalize(_ path: String) -> String {
            var parts: [Substring] = []
            for part in path.split(separator: "/", omittingEmptySubsequences: true) {
                if part == "." { continue }
                if part == ".." { _ = parts.popLast(); continue }
                parts.append(part)
            }
            return parts.joined(separator: "/")
        }

        /// The page's own title: its first line, "# Title".
        static func heading(of text: String) -> String? {
            for line in text.split(separator: "\n", omittingEmptySubsequences: false).prefix(5) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { continue }
                guard trimmed.hasPrefix("# ") else { return nil }
                let title = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                return title.isEmpty ? nil : MarkdownBlocks.inline(title).0
            }
            return nil
        }

        /// Notion nests lists and toggles with four spaces (or a tab) per level.
        static func indent(of line: String) -> Int {
            var spaces = 0
            for character in line {
                if character == " " { spaces += 1 } else if character == "\t" { spaces += 4 } else { break }
            }
            return spaces / 4
        }

        /// "[words](address)" or "![words](address)" filling the whole line. Addresses may
        /// hold parentheses (Notion doesn't encode them), so the last ")" ends it.
        static func wholeLineLink(_ line: String) -> (label: String, href: String, isImage: Bool)? {
            var body = Substring(line)
            let isImage = body.hasPrefix("!")
            if isImage { body = body.dropFirst() }
            guard body.hasPrefix("["), body.hasSuffix(")"), let middle = body.range(of: "](") else { return nil }
            let label = String(body[body.index(after: body.startIndex)..<middle.lowerBound])
            let href = String(body[middle.upperBound..<body.index(before: body.endIndex)])
            // "[a](b) and [c](d)" is two links in a sentence, not one on its own line.
            guard !href.isEmpty, !label.contains("]("), !href.contains("](") else { return nil }
            return (label, href, isImage)
        }

        static func isFileLike(_ href: String) -> Bool {
            let ext = ((href.removingPercentEncoding ?? href) as NSString).pathExtension.lowercased()
            return !ext.isEmpty && ext != "md" && ext != "csv" && ext.count <= 5
        }

        /// A callout's custom icon is written as an <img> tag: dropped, the words kept.
        static func withoutImageTags(_ text: String) -> String {
            var result = text
            while let start = result.range(of: "<img"), let end = result[start.upperBound...].range(of: ">") {
                result.removeSubrange(start.lowerBound..<end.upperBound)
            }
            return result.trimmingCharacters(in: .whitespaces)
        }

        /// Relations and files are written as "Name (path%20to%20page.md)": only names are kept.
        static func cleanCell(_ cell: String) -> String {
            var text = cell.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.contains("(") else { return text }
            var output = ""
            var rest = Substring(text)
            while let open = rest.range(of: " (") {
                let after = rest[open.upperBound...]
                if let close = after.firstIndex(of: ")"),
                   after[..<close].contains("%") || after[..<close].hasSuffix(".md") || after[..<close].contains("/") {
                    output += rest[..<open.lowerBound]
                    rest = after[after.index(after: close)...]
                } else {
                    output += rest[..<open.upperBound]
                    rest = after
                }
            }
            output += rest
            text = output
            return text
        }
    }
}

// MARK: - Column types

/// Guesses a database column's type from the values Notion exported.
enum ColumnGuess {
    static func column(named name: String, values: [String]) -> NotionImport.Column {
        let filled = values.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let lower = name.lowercased()
        guard !filled.isEmpty else {
            return NotionImport.Column(name: name, type: .text, options: [])
        }
        if filled.allSatisfy({ ["yes", "no", "true", "false", "sí", "si"].contains($0.lowercased()) }) {
            return NotionImport.Column(name: name, type: .checkbox, options: [])
        }
        if filled.allSatisfy({ number(from: $0) != nil }) {
            return NotionImport.Column(name: name, type: .number, options: [])
        }
        if let format = dateFormat(for: filled) {
            return NotionImport.Column(name: name, type: .date, options: [], dateFormat: format)
        }
        if filled.allSatisfy({ ($0.hasPrefix("http://") || $0.hasPrefix("https://")) && !$0.contains(" ") }) {
            return NotionImport.Column(name: name, type: .url, options: [])
        }

        let isShort = filled.allSatisfy { $0.count <= 60 && !$0.contains("\n") }
        let distinct = ordered(filled)
        let isStatusName = ["status", "estado", "state"].contains(lower)
        if isShort, isStatusName, distinct.count <= 12 {
            return NotionImport.Column(name: name, type: .status, options: distinct)
        }
        // Several choices in one cell, separated by commas, from a short list.
        if isShort, filled.contains(where: { $0.contains(", ") }) {
            let tokens = filled.flatMap(split)
            let choices = ordered(tokens)
            if choices.count <= 40, choices.count < tokens.count {
                return NotionImport.Column(name: name, type: .multiSelect, options: choices)
            }
        }
        if isShort, distinct.count <= max(2, min(30, filled.count / 2)) || (filled.count <= 3 && distinct.count < filled.count) {
            return NotionImport.Column(name: name, type: .select, options: distinct)
        }
        return NotionImport.Column(name: name, type: .text, options: [])
    }

    static func split(_ value: String) -> [String] {
        value.components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func ordered(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.filter { seen.insert($0).inserted }
    }

    /// A number as Notion writes it: "1,200", "$4.50", "45%", "-3".
    static func number(from text: String) -> Double? {
        var cleaned = text.trimmingCharacters(in: .whitespaces)
        for symbol in ["$", "€", "£", "¥", "%", ","] { cleaned = cleaned.replacingOccurrences(of: symbol, with: "") }
        cleaned = cleaned.trimmingCharacters(in: .whitespaces)
        guard !cleaned.isEmpty, cleaned.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" }), cleaned.contains(where: \.isNumber) else { return nil }
        return Double(cleaned)
    }

    /// Formats Notion writes dates in, by setting: full date, with or without time, and the
    /// numeric orders. Ranges ("A → B") are read by their start.
    static let dateFormats = [
        "MMMM d, yyyy h:mm a", "MMMM d, yyyy", "MMM d, yyyy h:mm a", "MMM d, yyyy",
        "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm", "yyyy-MM-dd", "yyyy/MM/dd h:mm a", "yyyy/MM/dd",
        "MM/dd/yyyy h:mm a", "MM/dd/yyyy", "dd/MM/yyyy h:mm a", "dd/MM/yyyy",
        "d MMMM yyyy", "d 'de' MMMM 'de' yyyy",
    ]

    static func dateFormat(for values: [String]) -> String? {
        for format in dateFormats where values.allSatisfy({ date(from: $0, format: format) != nil }) {
            return format
        }
        return nil
    }

    /// Whether every value is a date written this way, with one formatter for them all.
    static func reads(_ values: [String], as format: String) -> Bool {
        let formatter = formatter(format)
        return values.allSatisfy { date(from: $0, formatter) != nil }
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: format.contains("'de'") ? "es_ES" : "en_US_POSIX")
        formatter.dateFormat = format
        formatter.isLenient = false
        return formatter
    }

    static func date(from text: String, format: String) -> Date? { date(from: text, formatter(format)) }

    private static func date(from text: String, _ formatter: DateFormatter) -> Date? {
        let start = text.components(separatedBy: " → ").first?.trimmingCharacters(in: .whitespaces) ?? text
        guard let date = formatter.date(from: start) else { return nil }
        // Two-digit or out-of-range years mean the format doesn't fit.
        let year = Calendar(identifier: .gregorian).component(.year, from: date)
        return (1000...9999).contains(year) ? date : nil
    }
}

extension NotionImport.Column {
    /// A cell of this column as a value the app stores; option names stand in for option ids
    /// until the importer creates the options.
    public func value(of cell: String) -> CellValue {
        let text = cell.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return CellValue() }
        switch type {
        case .checkbox:
            return CellValue(bool: ["yes", "true", "sí", "si"].contains(text.lowercased()))
        case .number:
            return CellValue(number: ColumnGuess.number(from: text))
        case .date:
            return CellValue(date: dateFormat.flatMap { ColumnGuess.date(from: text, format: $0) })
        case .url:
            return CellValue(url: text)
        case .select, .status:
            return CellValue(optionIDs: [text])
        case .multiSelect:
            return CellValue(optionIDs: ColumnGuess.split(text))
        case .text, .relation, .person, .formula, .rollup, .createdTime, .editedTime, .uniqueID:
            return CellValue(text: text)
        }
    }
}
