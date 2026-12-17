import Foundation
import SwiftData
import Compression
import CoreGraphics
import JotfolkCore

// Bringing a Notion export into Jotfolk: the files of the ZIP (or folder) the person picked,
// and the importer that turns `NotionImport`'s plan into pages, blocks and databases.

// MARK: - Files

/// The files inside a Notion ZIP. Big workspaces come as a ZIP of ZIPs ("Export-…-Part-1.zip"),
/// which are opened too, so the person can pick the file Notion sent as it is.
public struct ZipExportFiles: NotionImport.Files {
    private let archives: [ZipReader]
    private let index: [String: (archive: Int, entry: ZipReader.Entry)]

    public var paths: [String] { Array(index.keys) }

    public init(url: URL) throws {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        try self.init(data: data)
    }

    public init(data: Data) throws {
        let outer = try ZipReader(data: data)
        var archives = [outer]
        let inner = outer.files.filter { $0.path.lowercased().hasSuffix(".zip") }
        let content = outer.files.filter { !$0.path.lowercased().hasSuffix(".zip") }
        // Only parts inside (and nothing of its own worth reading): open the parts.
        if !inner.isEmpty, !content.contains(where: { $0.path.lowercased().hasSuffix(".md") || $0.path.lowercased().hasSuffix(".csv") }) {
            archives = try inner.map { try ZipReader(data: outer.contents(of: $0, inflate: Self.inflate)) }
        }
        var index: [String: (Int, ZipReader.Entry)] = [:]
        for (number, archive) in archives.enumerated() {
            for entry in archive.files where !entry.path.lowercased().hasSuffix(".zip") || archives.count == 1 {
                index[entry.path] = (number, entry)
            }
        }
        self.archives = archives
        self.index = index
    }

    public func data(at path: String) throws -> Data {
        guard let found = index[path] else { throw CocoaError(.fileNoSuchFile) }
        return try archives[found.archive].contents(of: found.entry, inflate: Self.inflate)
    }

    /// Deflate undone by Apple's Compression framework (its ZLIB is raw Deflate, as in ZIP).
    public static let inflate: ZipReader.Inflate = { compressed, size in
        guard !compressed.isEmpty, size > 0 else { throw ZipReader.Failure.damaged("") }
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { (destination: UnsafeMutableRawBufferPointer) -> Int in
            compressed.withUnsafeBytes { (source: UnsafeRawBufferPointer) -> Int in
                guard let out = destination.bindMemory(to: UInt8.self).baseAddress,
                      let input = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(out, size, input, compressed.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw ZipReader.Failure.damaged("") }
        return output
    }
}

/// The files of an export the person already unzipped (Files does it with a tap).
public struct FolderExportFiles: NotionImport.Files {
    private let root: URL
    public let paths: [String]

    public init(url: URL) throws {
        root = url
        let rootPath = url.standardizedFileURL.path
        var found: [String] = []
        let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        while let file = enumerator?.nextObject() as? URL {
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let path = file.standardizedFileURL.path
            guard path.hasPrefix(rootPath) else { continue }
            found.append(String(path.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/")))
        }
        paths = found
    }

    public func data(at path: String) throws -> Data {
        try Data(contentsOf: root.appendingPathComponent(path), options: .mappedIfSafe)
    }
}

// MARK: - Importer

/// Creates the pages of a Notion export. Pages keep Notion's ids as their own, so links
/// between them resolve; nothing that was already in Jotfolk changes. Saves as it goes, so a
/// big workspace never holds everything in memory, and reports progress from 0 to 1.
@MainActor
public struct NotionImporter {
    public struct Summary: Sendable, Equatable {
        public var pages = 0
        public var databases = 0
        public var rows = 0
        public var files = 0
        /// Pictures and files the export pointed to but didn't contain, or couldn't be read.
        public var missingFiles = 0
        /// The pages created at the top level, to open or to undo the import.
        public var rootIDs: [UUID] = []
    }

    private let context: ModelContext
    private let repository: PageRepository
    private let names: DatabaseNames

    public init(context: ModelContext, names: DatabaseNames = .english) {
        self.context = context
        self.repository = PageRepository(context: context)
        self.names = names
    }

    public func run(
        _ plan: NotionImport.Plan,
        files: any NotionImport.Files,
        progress: (Double) -> Void = { _ in }
    ) async throws -> Summary {
        var state = State(total: max(1, plan.pageCount + plan.databaseCount + plan.rowCount))
        state.summary.missingFiles = plan.missingFiles
        var lastRoot = repository.rootPages().last?.sortKey
        do {
            for root in plan.roots {
                let key = FractionalIndex.key(after: lastRoot)
                lastRoot = key
                let page = try await create(root, parent: nil, sortKey: key, files: files, state: &state, progress: progress)
                state.summary.rootIDs.append(page.uuid)
            }
            try context.save()
            progress(1)
        } catch {
            // Stopped or failed half way: what came in goes to the Trash, not left in pieces.
            undo(state.summary)
            try? context.save()
            throw error
        }
        return state.summary
    }

    /// Moves what an import created to the Trash, where it can still be brought back.
    public func undo(_ summary: Summary) {
        for id in summary.rootIDs {
            if let page = repository.page(with: id), page.trashedAt == nil { repository.trash(page) }
        }
    }

    private struct State {
        var total: Int
        var done = 0
        var summary = Summary()
    }

    // MARK: Pages

    private func create(
        _ item: NotionImport.Page, parent: Page?, sortKey: String,
        files: any NotionImport.Files, state: inout State, progress: (Double) -> Void
    ) async throws -> Page {
        try Task.checkCancellation()
        let page = Page(uuid: item.id, title: item.title, icon: item.database == nil ? nil : "layout-list",
                        kind: item.database == nil ? .document : .database, sortKey: sortKey)
        context.insert(page)
        page.parent = parent
        if let database = item.database {
            fill(page, with: database, files: files, state: &state)
            state.summary.databases += 1
        } else {
            addBlocks(item.blocks, to: page, files: files, state: &state)
            state.summary.pages += 1
        }
        try await step(&state, progress: progress)

        let keys = (try? FractionalIndex.keys(count: item.children.count)) ?? []
        for (offset, child) in item.children.enumerated() {
            let key = offset < keys.count ? keys[offset] : FractionalIndex.key(after: nil)
            _ = try await create(child, parent: page, sortKey: key, files: files, state: &state, progress: progress)
        }
        return page
    }

    /// One more page done: every 25, save and let the screen draw.
    private func step(_ state: inout State, progress: (Double) -> Void) async throws {
        state.done += 1
        if state.done % 25 == 0 {
            try context.save()
            progress(Double(state.done) / Double(state.total))
            await Task.yield()
        }
    }

    private func addBlocks(_ items: [NotionImport.Block], to page: Page, files: any NotionImport.Files, state: inout State) {
        guard !items.isEmpty else { return }
        let keys = (try? FractionalIndex.keys(count: items.count)) ?? []
        for (offset, item) in items.enumerated() {
            let key = offset < keys.count ? keys[offset] : FractionalIndex.key(after: nil)
            let block = Block(type: item.type, plainText: item.text, sortKey: key, indent: max(0, min(item.indent, BlockEditing.maxIndent)))
            block.isChecked = item.isChecked
            if !item.rich.isEmpty { block.rich = item.rich.normalized(textLength: (item.text as NSString).length) }
            context.insert(block)
            block.page = page
            switch item.type {
            case .pageLink, .databaseEmbed:
                block.linkedPageID = item.target
            case .table:
                if let table = item.table { block.table = table }
            case .bookmark:
                if let url = item.url { block.bookmark = Bookmark(url: url) }
            case .image, .pdf, .file:
                if let path = item.file, let asset = asset(at: path, as: item.type, files: files) {
                    block.asset = asset
                    state.summary.files += 1
                } else {
                    // Unreadable: keep the file's name so nothing vanishes without a trace.
                    block.type = .paragraph
                    block.plainText = item.text.isEmpty ? ((item.file ?? "") as NSString).lastPathComponent : item.text
                    state.summary.missingFiles += 1
                }
            default:
                break
            }
        }
        page.plainTextCache = page.orderedBlocks.map(\.plainText).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func asset(at path: String, as type: BlockType, files: any NotionImport.Files) -> Asset? {
        guard let data = try? files.data(at: path), !data.isEmpty else { return nil }
        let kind: AssetKind = type == .image ? .image : type == .pdf ? .pdf : .file
        let asset = Asset(kind: kind, filename: (path as NSString).lastPathComponent)
        asset.data = data
        if kind == .pdf, let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider) {
            asset.pageCount = document.numberOfPages
        }
        context.insert(asset)
        return asset
    }

    // MARK: Databases

    private func fill(_ page: Page, with item: NotionImport.Database, files: any NotionImport.Files, state: inout State) {
        let database = Database()
        context.insert(database)
        page.database = database

        var properties: [PropertyDefinition] = []
        var optionIDs: [[String: String]] = []
        let propertyKeys = (try? FractionalIndex.keys(count: item.columns.count)) ?? []
        for (offset, column) in item.columns.enumerated() {
            let key = offset < propertyKeys.count ? propertyKeys[offset] : FractionalIndex.key(after: nil)
            let property = PropertyDefinition(name: column.name, type: column.type, sortKey: key)
            var config = PropertyConfig()
            var ids: [String: String] = [:]
            for name in column.options {
                let option = PropertyOption(name: name, color: config.nextColor, group: column.type == .status ? Self.statusGroup(of: name) : nil)
                config.options.append(option)
                ids[name] = option.id
            }
            context.insert(property)
            property.settings = config
            property.database = database
            properties.append(property)
            optionIDs.append(ids)
        }

        // Views: a table, and a board when something can group the rows.
        _ = repository.addView(names.table, type: .table, to: database)
        if let group = properties.first(where: { $0.type == .status }) ?? properties.first(where: { $0.type == .select }) {
            let board = repository.addView(names.board, type: .board, to: database)
            var config = board.settings
            config.groupBy = group.uuid
            board.settings = config
        }

        let rowKeys = (try? FractionalIndex.keys(count: item.rows.count)) ?? []
        for (offset, rowItem) in item.rows.enumerated() {
            let key = offset < rowKeys.count ? rowKeys[offset] : FractionalIndex.key(after: nil)
            let row = Page(uuid: rowItem.id, title: rowItem.title, kind: .row, sortKey: key)
            context.insert(row)
            row.rowOf = database
            for (column, property) in properties.enumerated() where column < rowItem.cells.count {
                var value = item.columns[column].value(of: rowItem.cells[column])
                guard !value.isEmpty(for: property.type) else { continue }
                value.optionIDs = value.optionIDs.compactMap { optionIDs[column][$0] }
                let stored = PropertyValue(propertyUUID: property.uuid)
                context.insert(stored)
                stored.row = row
                stored.text = value.text
                stored.number = value.number
                stored.date = value.date
                stored.bool = value.bool
                stored.optionIDs = property.type == .select || property.type == .status ? Array(value.optionIDs.prefix(1)) : value.optionIDs
                stored.url = value.url
            }
            addBlocks(rowItem.blocks, to: row, files: files, state: &state)
            let childKeys = (try? FractionalIndex.keys(count: rowItem.children.count)) ?? []
            for (index, child) in rowItem.children.enumerated() {
                // Subpages of a row are rare; they keep their text without going deeper.
                let childPage = Page(uuid: child.id, title: child.title, kind: .document, sortKey: index < childKeys.count ? childKeys[index] : "V")
                context.insert(childPage)
                childPage.parent = row
                addBlocks(child.blocks, to: childPage, files: files, state: &state)
                state.summary.pages += 1
            }
            state.summary.rows += 1
            state.done += 1
        }
    }

    /// Which part of a status board an option of Notion's belongs to, by its name.
    static func statusGroup(of name: String) -> StatusGroup {
        let lower = name.lowercased()
        if ["done", "complete", "completed", "finished", "hecho", "terminado", "listo", "completado", "archived"].contains(where: lower.contains) {
            return .done
        }
        if ["progress", "doing", "started", "review", "curso", "haciendo", "proceso", "revisión"].contains(where: lower.contains) && !lower.contains("not started") {
            return .inProgress
        }
        return .toDo
    }
}
