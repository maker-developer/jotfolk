import Foundation
import SwiftData
import JotfolkCore

// Code projects made of pages: a page named like a file ("ContentView.swift") is that file,
// a page that holds files is a folder, and the top folder is the project. Nothing new is
// stored: the names say it all, so the projects the assistant already wrote are recognised
// as they are, and everything syncs as ordinary pages.

extension Page {
    /// The file this page is, from its name alone ("index.html", "README.md").
    public var fileType: FileType? {
        kind == .document ? FileType(fileName: title) : nil
    }
}

/// One entry of a project's tree.
public struct ProjectNode: Identifiable {
    public enum Role: Equatable {
        case file(FileType)
        case folder
        /// A page of ordinary notes inside the project: it travels as Markdown.
        case note
    }

    public let page: Page
    public let role: Role
    /// "Views/ContentView.swift".
    public let path: String
    public let depth: Int
    public var children: [ProjectNode]

    public var id: UUID { page.uuid }
    public var name: String { (path as NSString).lastPathComponent }
    public var fileType: FileType? {
        if case .file(let type) = role { return type }
        return nil
    }
    public var isFolder: Bool { role == .folder }

    /// This node and everything under it, in tree order.
    public var flattened: [ProjectNode] { [self] + children.flatMap(\.flattened) }
}

/// What the project panel shows: what kind of project it is, its map and its languages.
public struct ProjectSummary {
    public struct Language: Identifiable, Equatable {
        public var label: String
        public var tint: UInt32
        public var lines: Int
        public var id: String { label }
    }

    public var kind: ProjectKind
    public var index: ProjectIndex
    /// Shares of the project's lines, largest first.
    public var languages: [Language]
    public var fileCount: Int
    public var folderCount: Int
}

/// A project packed to share: a ZIP of a folder, or a Swift Playgrounds `.swiftpm` in a ZIP.
public struct ProjectArchive {
    public var filename: String
    public var data: Data
    public var fileCount: Int
}

/// What an imported ZIP became.
public struct ProjectImport {
    public var root: Page
    public var fileCount: Int
    /// Files left out: binaries, oversized ones, build output.
    public var skipped: [String]
}

public enum ProjectError: Error, Equatable, LocalizedError {
    case badPath(String)
    case notAFolder(String)
    case nothingToImport
    case tooBig

    public var errorDescription: String? {
        switch self {
        case .badPath(let path): "“\(path)” isn't a path inside the project."
        case .notAFolder(let name): "“\(name)” is a file, so nothing can go inside it."
        case .nothingToImport: "The archive has no files Jotfolk can open."
        case .tooBig: "The archive is too big to import."
        }
    }
}

extension PageRepository {
    // MARK: - Recognising projects

    /// True when nothing is written on the page: no blocks, or only empty lines.
    public func hasNoContent(_ page: Page) -> Bool {
        (page.blocks ?? []).allSatisfy {
            $0.type == .paragraph && $0.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func liveChildren(_ page: Page) -> [Page] {
        (page.children ?? []).filter { $0.trashedAt == nil && $0.kind == .document }
    }

    private func hasFileChild(_ page: Page) -> Bool {
        liveChildren(page).contains { FileType(fileName: $0.title) != nil }
    }

    /// Holds files, directly or through empty folders.
    private func holdsFiles(_ page: Page, depth: Int = 0) -> Bool {
        guard depth < 16 else { return false }
        return liveChildren(page).contains {
            FileType(fileName: $0.title) != nil || (hasNoContent($0) && holdsFiles($0, depth: depth + 1))
        }
    }

    /// A page that can be a project or one of its folders: it holds files, directly, or through
    /// empty folders when it's empty itself.
    private func isFolderOfFiles(_ page: Page) -> Bool {
        guard page.kind == .document, page.trashedAt == nil, FileType(fileName: page.title) == nil else { return false }
        return hasFileChild(page) || (hasNoContent(page) && holdsFiles(page))
    }

    /// The project a page belongs to: the topmost of the folders of files it's in. `nil` for
    /// pages outside any project.
    public func projectRoot(of page: Page) -> Page? {
        guard page.kind == .document, !page.isTrashed else { return nil }
        var current: Page? = isFolderOfFiles(page) ? page : page.parent
        var root: Page?
        var steps = 0
        while let candidate = current, steps < 32, isFolderOfFiles(candidate) {
            root = candidate
            current = candidate.parent
            steps += 1
        }
        return root
    }

    public func isProjectRoot(_ page: Page) -> Bool {
        projectRoot(of: page)?.uuid == page.uuid
    }

    /// The file a page is: by its name, or, inside a project, by any short extension.
    public func fileType(of page: Page) -> FileType? {
        if let type = page.fileType { return type }
        guard page.kind == .document, liveChildren(page).isEmpty, projectRoot(of: page) != nil else { return nil }
        return FileType(projectFileName: page.title)
    }

    // MARK: - Tree

    /// The project's files and folders: folders first, then files, by name, like Finder.
    public func projectTree(_ root: Page) -> [ProjectNode] {
        nodes(in: root, prefix: "", depth: 0)
    }

    private func nodes(in page: Page, prefix: String, depth: Int) -> [ProjectNode] {
        guard depth < 16 else { return [] }
        let made = liveChildren(page).map { child -> ProjectNode in
            let children = liveChildren(child)
            let type = FileType(fileName: child.title) ?? (children.isEmpty ? FileType(projectFileName: child.title) : nil)
            if let type, children.isEmpty {
                return ProjectNode(page: child, role: .file(type), path: prefix + type.name, depth: depth, children: [])
            }
            let name = ProjectPath.safeName(child.title)
            if children.isEmpty {
                return ProjectNode(page: child, role: .note, path: prefix + name + ".md", depth: depth, children: [])
            }
            return ProjectNode(page: child, role: .folder, path: prefix + name, depth: depth, children: nodes(in: child, prefix: prefix + name + "/", depth: depth + 1))
        }
        return made.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Every file of the project (notes included), in tree order.
    public func projectFiles(_ root: Page) -> [ProjectNode] {
        projectTree(root).flatMap(\.flattened).filter { !$0.isFolder }
    }

    /// The page at a path inside the project ("Views/ContentView.swift"); names match ignoring
    /// case and accents when nothing matches exactly.
    public func page(atPath path: String, in root: Page) -> Page? {
        guard let parts = ProjectPath.components(path), !parts.isEmpty else { return nil }
        var current = root
        for part in parts {
            let children = liveChildren(current)
            let exact = children.first { $0.title == part || ProjectPath.safeName($0.title) == part }
            let folded = children.first { Self.fold($0.title) == Self.fold(part) }
            // A note travels as "Name.md": its path names it with the extension.
            let note = part.hasSuffix(".md") ? children.first { Self.fold($0.title) == Self.fold(String(part.dropLast(3))) && liveChildren($0).isEmpty && $0.fileType == nil } : nil
            guard let next = exact ?? folded ?? note else { return nil }
            current = next
        }
        return current
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Reading and writing files

    /// A file's whole text, as it would be saved on disk.
    public func text(ofFile page: Page) -> String {
        let type = fileType(of: page)
        let blocks = page.orderedBlocks
        if type?.kind == .markdown || type == nil {
            return Self.fileMarkdown(PageExporter(page: page).markdown(of: blocks))
        }
        let parts = blocks.compactMap { block -> String? in
            switch block.type {
            case .code: block.plainText
            case .table: block.table.markdown
            case .sheet: block.workbook.markdown()
            case .image, .canvas, .pdf, .divider, .databaseEmbed: nil
            default: block.plainText
            }
        }
        return parts.joined(separator: "\n")
    }

    /// The exporter writes headings one level down, under the page's title; a Markdown file
    /// has no title above it, so its headings go back up: "## " is "# " again.
    static func fileMarkdown(_ exported: String) -> String {
        var inCode = false
        let lines = exported.components(separatedBy: "\n").map { line -> String in
            if line.hasPrefix("```") { inCode.toggle() }
            guard !inCode, line.hasPrefix("##") else { return line }
            for (from, to) in [("#### ", "### "), ("### ", "## "), ("## ", "# ")] where line.hasPrefix(from) {
                return to + line.dropFirst(from.count)
            }
            return line
        }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
        return text.isEmpty ? "" : text + "\n"
    }

    /// The picture of an image file.
    public func imageData(ofFile page: Page) -> Data? {
        page.orderedBlocks.first { $0.type == .image }?.asset?.data
    }

    /// True when a code or text file is one code block (or empty): the file editor shows it.
    /// A file the assistant wrote in several blocks can be merged with `mergeIntoOneFile`.
    public func isSingleFile(_ page: Page) -> Bool {
        let blocks = page.orderedBlocks
        return blocks.isEmpty || (blocks.count == 1 && (blocks[0].type == .code || hasNoContent(page)))
    }

    /// Replaces a file's content with this text: one code block for code and plain text,
    /// real blocks for Markdown.
    public func setText(ofFile page: Page, _ text: String) {
        let type = fileType(of: page)
        if type?.kind == .markdown || type == nil {
            for block in page.orderedBlocks { deleteBlock(block) }
            writeMarkdown(text, to: page)
            page.updatedAt = .now
            return
        }
        let blocks = page.orderedBlocks
        let block: Block
        if blocks.count == 1, blocks[0].type == .code {
            block = blocks[0]
        } else {
            for old in blocks { deleteBlock(old) }
            block = appendBlock(to: page, type: .code)
        }
        setText(block, text)
        if block.codeLanguage != type?.language { setCodeLanguage(block, type?.language) }
        page.updatedAt = .now
        refreshPlainText(of: page)
    }

    /// A file written in several blocks becomes one code block with all of it.
    public func mergeIntoOneFile(_ page: Page) {
        setText(ofFile: page, text(ofFile: page))
    }

    /// Markdown as blocks, headings of every level included.
    func writeMarkdown(_ text: String, to page: Page) {
        var cursor = page.orderedBlocks.last
        for line in MarkdownBlocks.lines(text, exactHeadings: true).prefix(2000) {
            if line.type == .table, let table = TableContent(markdown: line.text) {
                cursor = insertTable(in: page, after: cursor, content: table)
                continue
            }
            let block = insertBlock(in: page, after: cursor, type: line.type, text: line.text, indent: line.indent)
            if line.isChecked { setChecked(block, true) }
            if !line.rich.isEmpty { setText(block, line.text, rich: line.rich) }
            if line.type == .code, let language = line.language { setCodeLanguage(block, language) }
            cursor = block
        }
        refreshPlainText(of: page)
    }

    /// Writes a file at a path inside the project, making the folders it needs. Answers the
    /// file's page and the pages this call made (folders, and the file if it's new).
    @discardableResult
    public func writeFile(at path: String, text: String, in root: Page) throws -> (page: Page, created: [Page]) {
        guard let parts = ProjectPath.components(path), let name = parts.last else { throw ProjectError.badPath(path) }
        var created: [Page] = []
        var folder = root
        for part in parts.dropLast() {
            if let existing = liveChildren(folder).first(where: { Self.fold($0.title) == Self.fold(part) }) {
                guard FileType(fileName: existing.title) == nil else { throw ProjectError.notAFolder(existing.title) }
                folder = existing
            } else {
                let made = createPage(title: part, parent: folder)
                created.append(made)
                folder = made
            }
        }
        let page: Page
        if let existing = liveChildren(folder).first(where: { $0.title == name }) ?? liveChildren(folder).first(where: { Self.fold($0.title) == Self.fold(name) }) {
            guard liveChildren(existing).isEmpty else { throw ProjectError.notAFolder(existing.title) }
            page = existing
        } else {
            page = createPage(title: name, parent: folder)
            created.append(page)
        }
        setText(ofFile: page, text)
        return (page, created)
    }

    /// Adds a picture file (from an import) at a path.
    @discardableResult
    func writeImage(at path: String, data: Data, in root: Page) throws -> (page: Page, created: [Page]) {
        let made = try writeFile(at: path, text: "", in: root)
        for block in made.page.orderedBlocks { deleteBlock(block) }
        insertImage(in: made.page, after: nil, data: data, filename: made.page.title)
        return made
    }

    // MARK: - Map

    /// The text of every file and note, in tree order (pictures left out).
    private func projectTexts(_ root: Page) -> [(node: ProjectNode, text: String)] {
        projectFiles(root).compactMap { node in
            if node.fileType?.kind == .image { return nil }
            return (node, text(ofFile: node.page))
        }
    }

    private func makeIndex(_ texts: [(node: ProjectNode, text: String)]) -> ProjectIndex {
        ProjectIndex(files: texts.map { item in
            let type = item.node.fileType
            return (path: item.node.path, text: item.text, language: type == nil || type?.kind == .markdown ? nil : type?.language)
        })
    }

    /// The project's code map: what each file declares and uses.
    public func index(of root: Page) -> ProjectIndex {
        makeIndex(projectTexts(root))
    }

    public func summary(of root: Page) -> ProjectSummary {
        let tree = projectTree(root).flatMap(\.flattened)
        let files = tree.filter { !$0.isFolder }
        let texts = projectTexts(root)
        let index = makeIndex(texts)
        let lines = Dictionary(index.files.map { ($0.path, $0.lines) }, uniquingKeysWith: { a, _ in a })
        var languages: [String: ProjectSummary.Language] = [:]
        for node in files {
            // A note counts as Markdown.
            guard let type = node.fileType ?? FileType(fileName: "README.md") else { continue }
            // Pictures count by file, at a few lines' weight, so they show without taking over.
            let weight = type.kind == .image ? 4 : (lines[node.path] ?? 0)
            languages[type.family, default: .init(label: type.family, tint: type.tint, lines: 0)].lines += weight
        }
        let sorted = languages.values.filter { $0.lines > 0 }.sorted { ($0.lines, $1.label) > ($1.lines, $0.label) }
        let kind = ProjectKind.detect(texts.map { (path: $0.node.path, text: $0.text) })
        return ProjectSummary(kind: kind, index: index, languages: sorted, fileCount: files.count, folderCount: tree.count - files.count)
    }

    // MARK: - New projects

    /// A project from a template: its folder and every file, ready to open.
    @discardableResult
    public func createProject(from template: ProjectTemplate, named name: String, parent: Page? = nil) -> Page {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? template.suggestedName : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = createPage(title: title, icon: "folder", parent: parent)
        for file in template.files(named: title) {
            _ = try? writeFile(at: file.path, text: file.text, in: root)
        }
        return root
    }

    /// Writes (or rewrites) the project's README from its files as they are now.
    @discardableResult
    public func writeReadme(for root: Page) -> Page? {
        let kind = summary(of: root).kind
        let text = ProjectReadme.generated(name: root.title, kind: kind, index: index(of: root))
        return try? writeFile(at: existingReadmePath(in: root) ?? "README.md", text: text, in: root).page
    }

    public func existingReadmePath(in root: Page) -> String? {
        liveChildren(root).first { $0.title.lowercased() == "readme.md" || $0.title == "README" }?.title
    }

    // MARK: - Export

    /// The project as a ZIP of its folder. As a playground, the folder is `Name.swiftpm` with
    /// a Swift Playgrounds manifest, ready to open and run.
    public func exportArchive(of root: Page, asPlayground: Bool = false, date: Date = .now) -> ProjectArchive {
        let base = ProjectPath.safeName(root.title.replacingOccurrences(of: ".swiftpm", with: ""), fallback: "Project")
        let folder = asPlayground ? base + ".swiftpm" : base
        var writer = ZipWriter(date: date)
        var count = 0
        var paths = Set<String>()
        func add(_ path: String, _ data: Data) {
            guard paths.insert(path.lowercased()).inserted else { return }
            writer.add(folder + "/" + path, data)
            count += 1
        }
        for node in projectTree(root).flatMap(\.flattened) {
            switch node.role {
            case .folder:
                // A folder's own words, if it has any, travel as its README.
                if !hasNoContent(node.page), !liveChildren(node.page).contains(where: { $0.title.lowercased() == "readme.md" }) {
                    add(node.path + "/README.md", Data(PageExporter(page: node.page).markdown.utf8))
                }
            case .note:
                add(node.path, Data(PageExporter(page: node.page).markdown.utf8))
            case .file(let type):
                if asPlayground, node.path == "Package.swift", !PlaygroundManifest.isPlayground(text(ofFile: node.page)) {
                    continue // replaced by the playground's own manifest below
                }
                if type.kind == .image {
                    if let data = imageData(ofFile: node.page) { add(node.path, data) }
                } else {
                    add(node.path, Data(text(ofFile: node.page).utf8))
                }
            }
        }
        if asPlayground, !paths.contains("package.swift") {
            add("Package.swift", Data(PlaygroundManifest.text(name: base).utf8))
        }
        if !paths.contains("readme.md") {
            let readme = hasNoContent(root)
                ? ProjectReadme.generated(name: root.title, kind: summary(of: root).kind, index: index(of: root))
                : PageExporter(page: root).markdown
            add("README.md", Data(readme.utf8))
        }
        return ProjectArchive(filename: folder + ".zip", data: writer.archive(), fileCount: count)
    }

    // MARK: - Import

    /// Folders that are build output or tools' own, never the project's code.
    static let ignoredFolders: Set<String> = [
        "__MACOSX", ".git", ".svn", ".hg", "node_modules", ".build", "build", "DerivedData", "xcuserdata",
        "Pods", "__pycache__", ".venv", "venv", ".idea", ".vscode", ".next", "dist", ".gradle", ".swiftpm",
    ]
    static let ignoredFiles: Set<String> = [".DS_Store", "Thumbs.db", ".localized"]

    /// Makes a project from a ZIP: its folders and files as pages, code as code, Markdown as
    /// blocks, pictures as pictures. Build output and binaries are left out.
    public func importProject(zip data: Data, named fallbackName: String, parent: Page? = nil, inflate: ZipReader.Inflate) throws -> ProjectImport {
        guard data.count < 200_000_000 else { throw ProjectError.tooBig }
        let reader = try ZipReader(data: data)
        var skipped: [String] = []
        var entries: [(parts: [String], entry: ZipReader.Entry)] = []
        for entry in reader.files {
            guard let parts = ProjectPath.components(entry.path), let name = parts.last else { continue }
            if parts.dropLast().contains(where: { Self.ignoredFolders.contains($0) }) || Self.ignoredFiles.contains(name) || name.hasPrefix("._") {
                continue
            }
            if entry.isEncrypted { skipped.append(entry.path); continue }
            entries.append((parts, entry))
        }
        guard !entries.isEmpty else { throw ProjectError.nothingToImport }
        // One folder around everything is the project itself: its name is the project's.
        var name = fallbackName
        if let first = entries.first?.parts.first, entries.allSatisfy({ $0.parts.count > 1 && $0.parts.first == first }) {
            name = first.hasSuffix(".swiftpm") ? String(first.dropLast(8)) : first
            entries = entries.map { (Array($0.parts.dropFirst()), $0.entry) }
        }
        let root = createPage(title: name.isEmpty ? "Project" : name, icon: "folder", parent: parent)
        var count = 0
        for (parts, entry) in entries.sorted(by: { $0.parts.joined(separator: "/") < $1.parts.joined(separator: "/") }) {
            let path = parts.joined(separator: "/")
            guard count < 500 else { skipped.append(path); continue }
            let type = FileType(projectFileName: parts.last!)
            if type?.kind == .image {
                guard entry.size <= 8_000_000, let bytes = try? reader.contents(of: entry, inflate: inflate) else { skipped.append(path); continue }
                if (try? writeImage(at: path, data: bytes, in: root)) != nil { count += 1 } else { skipped.append(path) }
                continue
            }
            guard entry.size <= 1_000_000, let bytes = try? reader.contents(of: entry, inflate: inflate),
                  !bytes.contains(0), let text = String(data: bytes, encoding: .utf8)
            else { skipped.append(path); continue }
            if (try? writeFile(at: path, text: text, in: root)) != nil { count += 1 } else { skipped.append(path) }
        }
        return ProjectImport(root: root, fileCount: count, skipped: skipped)
    }
}
